// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import os
import PestoCore
import SwiftData

/// The set AutoFill inserts from (ADR 0022): written a moment after the history changes and when Pesto leaves the
/// foreground, emptied by Clear History, and removed with its key when the setting is off or there is no history.
extension MobileAppState {
    private nonisolated static let quickInsertLogger = Logger(
        subsystem: AppIdentity.logSubsystem,
        category: "QuickInsert"
    )

    func startQuickInsert(container: ModelContainer) {
        Self.migrateQuickInsertSettingsIfNeeded()
        Self.migrateKeyboardSizeIfNeeded()
        quickInsertObserver = ModelSaveObserver.observeChanges(in: container) { [weak self] change in
            if let change, change.touchesNoClip, !change.touchesPinboard { return }
            self?.quickInsertHistoryChanged()
        }
        Task { await writeQuickInsertAsync() }
    }

    /// Medium was dropped (ADR 0022): Settings' picker shows only a stored value it has a row for.
    static func migrateKeyboardSizeIfNeeded(defaults: UserDefaults = AppDefaults.store) {
        let stored = defaults.value(for: Setting.keyboardSize)
        if let size = KeyboardSize(rawValue: stored), size.rawValue != stored {
            defaults.set(size.rawValue, for: Setting.keyboardSize)
        }
    }

    static func migrateQuickInsertSettingsIfNeeded(defaults: UserDefaults = AppDefaults.store) {
        guard defaults.object(forKey: Setting.keyboardEnabled.name) == nil,
              defaults.object(forKey: Setting.autoFillEnabled.name) == nil,
              defaults.value(for: Setting.quickInsertEnabled) else { return }
        defaults.set(true, for: Setting.keyboardEnabled)
        defaults.set(true, for: Setting.autoFillEnabled)
    }

    func reconcileKeyboardSize(
        defaults: UserDefaults = AppDefaults.store,
        store: KeyboardSizeStore? = .current
    ) {
        guard !isHistoryLockedNow(),
              let record = store?.load(),
              record.size.rawValue != defaults.value(for: Setting.keyboardSize) else { return }
        if let setStamp = quickInsert?.file.modificationDate, record.updatedAt < setStamp {
            return
        }
        defaults.set(record.size.rawValue, for: Setting.keyboardSize)
        writeQuickInsert()
    }

    func quickInsertHistoryChanged() {
        guard quickInsert?.isEnabled() == true else { return }
        quickInsertNeedsWrite = true
        scheduleQuickInsertRewrite(delay: QuickInsertPolicy.rewriteDelay)
    }

    func scheduleQuickInsertBackfill() {
        guard quickInsert?.isEnabled() == true else { return }
        quickInsertNeedsWrite = true
        scheduleQuickInsertRewrite(delay: quickInsertBackfillDelay)
    }

    private func scheduleQuickInsertRewrite(delay: Duration) {
        quickInsertRewrite?.cancel()
        quickInsertRewrite = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.writeQuickInsertAsync()
        }
    }

    func quickInsertSettingChanged() {
        if quickInsert?.isEnabled() == true { writeQuickInsert() } else { removeQuickInsert() }
    }

    /// What a background sync exchange leaves behind for the keyboard: the clips it pulled are in the set before iOS
    /// is told the task is done, since the app may not run again until the person opens it.
    func refreshQuickInsertAfterBackgroundSync(exchanged: Bool) async {
        guard exchanged, quickInsert?.isEnabled() == true else { return }
        await startQuickInsertWrite(makesPictures: false)?.value
    }

    func writeQuickInsertAsync() async {
        await startQuickInsertWrite()?.value
    }

    /// Until no write is running or due: a clip saved while the app leaves asks for a write of its own, and that one
    /// replaces the write already running.
    func quickInsertSettled() async {
        var last: Task<Void, Never>?
        while let latest = quickInsertRewrite ?? quickInsertWrites, latest != last {
            await latest.value
            last = latest
        }
    }

    private struct QuickInsertWriteContext {
        let expectedGeneration: UInt64
        let container: ModelContainer
        let now: Date
        let expiresAt: Date?
        let options: QuickInsertSelection.Options
        let origin: QuickInsertOrigin
        let textCache: QuickInsertSelection.CleanTextCache
        let makesPictures: Bool
        let thumbSync: @Sendable (QuickInsertSet, ModelContainer, QuickInsertThumbStore, SymmetricKey) async -> Void
    }

    @discardableResult
    func startQuickInsertWrite(makesPictures: Bool = true) -> Task<Void, Never>? {
        guard keyRecoveryState == nil else { return nil }
        quickInsertRewrite?.cancel()
        quickInsertRewrite = nil
        quickInsertNeedsWrite = false
        quickInsertGeneration &+= 1
        let expectedGeneration = quickInsertGeneration
        guard let target = quickInsert else { return nil }
        _ = isHistoryLockedNow()
        if historyLock.holdsOutsideSurfaces, target.isEnabled() {
            emptyQuickInsert()
            return nil
        }
        guard target.isEnabled() else {
            if target.file.exists { removeQuickInsert() }
            return nil
        }
        guard let container = historyContainer else { return nil }
        let previous = quickInsertWrites
        let previousPictures = quickInsertPictures
        previous?.cancel()
        previousPictures?.cancel()
        let now = clock()
        let writeContext = QuickInsertWriteContext(
            expectedGeneration: expectedGeneration,
            container: container,
            now: now,
            expiresAt: historyLock.outsideExpiresAt(at: now),
            options: target.options(),
            origin: QuickInsertOrigin(
                device: CardFootLineView.device,
                peerDeviceNames: peerDeviceNames,
                catalogColors: sourceApps.colorsByBundleID
            ),
            textCache: quickInsertTextCache,
            makesPictures: makesPictures,
            thumbSync: quickInsertThumbSync ?? Self.syncThumbnailsLoggingFailure
        )
        let next = Task { [weak self] in
            await previous?.value
            await previousPictures?.value
            await self?.performQuickInsertWrite(writeContext)
        }
        quickInsertWrites = next
        return next
    }

    private func performQuickInsertWrite(_ context: QuickInsertWriteContext) async {
        guard canCommitQuickInsert(expectedGeneration: context.expectedGeneration) != nil else {
            return
        }
        let storeGeneration = StoreMutationGate.generation(for: context.container)
        do {
            let set = try await Self.buildQuickInsertSet(
                container: context.container, now: context.now, options: context.options,
                origin: context.origin, cleanTextCache: context.textCache
            )
            .withExpiresAt(context.expiresAt)
            .attachingAppIcons(appIcon)
            guard let stillTarget = canCommitQuickInsert(expectedGeneration: context.expectedGeneration) else { return }
            if StoreMutationGate.generation(for: context.container) != storeGeneration {
                quickInsertHistoryChanged()
                return
            }
            let key = try stillTarget.keys.loadOrCreate()
            // Write the sealed clip list FIRST so switching apps immediately or cancelling mid-thumbnail work never
            // leaves the keyboard blank or stale (Cook #4). Coalesce Darwin notifications to a single post after
            // thumbnails and GIFs finish (or on early exit/cancellation via defer) so an open keyboard doesn't
            // re-decrypt 3x per copy burst (K2.3).
            stillTarget.pictures.keepOnly(set)
            try stillTarget.file.write(set, with: key)
            var postedNotification = false
            defer {
                if !postedNotification {
                    Self.postQuickInsertUpdatedNotification()
                }
            }
            try? KeyboardSizeStore(root: stillTarget.file.root).saveTheme(
                set.accent,
                fallbackSize: set.keyboardSize,
                at: set.createdAt
            )
            lastQuickInsertSet = set
            quickInsertNeedsWrite = false

            await context.thumbSync(set, context.container, stillTarget.thumbs, key)
            guard let writeTarget = canCommitQuickInsert(expectedGeneration: context.expectedGeneration) else {
                cleanupSidecarsIfInactive(stillTarget)
                return
            }
            guard await syncQuickInsertGIFs(for: set, context: context, target: writeTarget, key: key) else { return }
            guard canCommitQuickInsert(expectedGeneration: context.expectedGeneration) != nil else {
                cleanupSidecarsIfInactive(writeTarget)
                return
            }
            postedNotification = true
            Self.postQuickInsertUpdatedNotification()
            syncQuickInsertPictures(.init(
                set: set, container: context.container, target: writeTarget, key: key,
                makesNew: context.makesPictures, expectedGeneration: context.expectedGeneration
            ))
        } catch is CancellationError {
            // Cancelled by a newer write or app suspension: keep the previously written valid file intact.
            return
        } catch {
            handleQuickInsertWriteFailure(error, expectedGeneration: context.expectedGeneration)
        }
    }

    private func syncQuickInsertGIFs(
        for set: QuickInsertSet,
        context: QuickInsertWriteContext,
        target: QuickInsertTarget,
        key: SymmetricKey
    ) async
    -> Bool {
        let gifsStore = target.gifs
        do {
            switch quickInsertPicturesUse(of: target) {
            case .none: gifsStore.removeAll()
            case .keyboard:
                try await Self.syncAnimatedGIFs(for: set, in: context.container, store: gifsStore, key: key)
            }
            return true
        } catch is CancellationError {
            return false
        } catch {
            guard quickInsertGeneration == context.expectedGeneration else { return false }
            Self.quickInsertLogger
                .error("Quick-insert GIFs not synced: \(error.localizedDescription, privacy: .public)")
            gifsStore.removeAll()
            return true
        }
    }

    private func handleQuickInsertWriteFailure(_ error: any Error, expectedGeneration: UInt64) {
        guard quickInsertGeneration == expectedGeneration else { return }
        Self.quickInsertLogger
            .error("The AutoFill set was not written: \(error.localizedDescription, privacy: .public)")
        lastQuickInsertSet = nil
        quickInsertTextCache.removeAll()
        // Never leave an older sealed set behind on a real write/Keychain failure: it may hold clips deleted or
        // marked secret since the previous write.
        if let currentTarget = quickInsert {
            currentTarget.file.remove()
            currentTarget.removeSidecars()
            Self.postQuickInsertUpdatedNotification()
        }
    }

    private nonisolated static func postQuickInsertUpdatedNotification() {
        let name = CFNotificationName(AppIdentity.quickInsertDidUpdateNotification as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, nil, nil, true)
    }

    func canCommitQuickInsert(expectedGeneration: UInt64) -> QuickInsertTarget? {
        guard quickInsertGeneration == expectedGeneration,
              keyRecoveryState == nil,
              let target = quickInsert,
              target.isEnabled(),
              !historyLock.holdsOutsideSurfaces else { return nil }
        return target
    }

    func cleanupSidecarsIfInactive(_ target: QuickInsertTarget) {
        if historyLock.holdsOutsideSurfaces || quickInsert?.isEnabled() != true {
            target.removeSidecars()
        }
    }

    @concurrent
    private static func buildQuickInsertSet(
        container: ModelContainer,
        now: Date,
        options: QuickInsertSelection.Options,
        origin: QuickInsertOrigin,
        cleanTextCache: QuickInsertSelection.CleanTextCache
    ) async throws
        -> QuickInsertSet
    {
        try QuickInsertSelection.set(
            in: container, now: now, options: options,
            source: {
                CardFootLine.source(
                    CardFootLine.origin(of: $0, peerDeviceNames: origin.peerDeviceNames), device: origin.device
                )
            },
            sourceApp: { sourceAppLook(of: $0, catalogColors: origin.catalogColors) },
            cleanTextCache: cleanTextCache
        )
    }

    /// Writes the thumbnail sidecars the set lists, making only the ones whose picture changed; a failure leaves the
    /// set to be written with placeholders and the sidecars removed.
    @concurrent
    private static func syncThumbnailsLoggingFailure(
        for set: QuickInsertSet, in container: ModelContainer, store: QuickInsertThumbStore, key: SymmetricKey
    ) async {
        syncThumbnailsNow(for: set, in: ModelContext(container), store: store, key: key)
    }

    nonisolated static func syncThumbnailsNow(
        for set: QuickInsertSet, in context: ModelContext, store: QuickInsertThumbStore, key: SymmetricKey
    ) {
        do {
            try store.sync(wanted: QuickInsertThumbStore.wanted(for: set, in: context), with: key)
        } catch {
            quickInsertLogger
                .error("Quick-insert thumbnails not synced: \(error.localizedDescription, privacy: .public)")
            store.removeAll()
        }
    }

    /// What a clip's foot line and glow are read from, handed to the build off the main actor.
    @concurrent
    private static func syncAnimatedGIFs(
        for set: QuickInsertSet,
        in container: ModelContainer,
        store: QuickInsertGIFStore,
        key: SymmetricKey
    ) async throws {
        let context = ModelContext(container)
        let wanted = wantedAnimatedGIFs(for: set, in: context)
        try store.sync(wanted: wanted, with: key)
    }

    /// Builds lazy GIF sync descriptors for animated entries in `set`, so unchanged revisions skip decryption and
    /// re-sealing.
    nonisolated static func wantedAnimatedGIFs(
        for set: QuickInsertSet,
        in context: ModelContext
    )
    -> [QuickInsertGIFStore.Wanted] {
        let container = context.container
        var seen = Set<UUID>()
        var descriptors: [(id: UUID, revision: String)] = []
        for entry in set.entries where entry.isAnimated {
            guard seen.insert(entry.id).inserted else { continue }
            let revision = entry.thumbnailRevision ?? "v1"
            descriptors.append((id: entry.id, revision: revision))
            if descriptors.count >= QuickInsertGIFStore.maxGIFCount { break }
        }
        struct SealedGIFDTO {
            let ciphertext: Data
            let nonce: Data
            let aad: Data?
        }
        return descriptors.map { descriptor in
            let clipID = descriptor.id
            return QuickInsertGIFStore.Wanted(id: clipID, revision: descriptor.revision) {
                let sealed: SealedGIFDTO? = StoreMutationGate.withReadLock(for: container) {
                    autoreleasepool {
                        let fresh = ModelContext(container)
                        var fetch = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == clipID })
                        fetch.fetchLimit = 1
                        fetch.relationshipKeyPathsForPrefetching = [\.blob]
                        guard let item = try? fresh.fetch(fetch).first,
                              let blob = item.blob,
                              !blob.aadBound || blob.item != nil,
                              blob.mimeType == "com.compuserve.gif" || blob.mimeType == "public.gif" else
                        {
                            return nil
                        }
                        return SealedGIFDTO(
                            ciphertext: StoreMutationGate.copyDetached(blob.encryptedData),
                            nonce: StoreMutationGate.copyDetached(blob.nonceData),
                            aad: blob.associatedData
                        )
                    }
                }
                guard let sealed,
                      let data = try? BlobEncryption().decrypt(
                          .init(ciphertext: sealed.ciphertext, nonce: sealed.nonce),
                          associatedData: sealed.aad
                      ),
                      data.isGIF else { return nil }
                return data
            }
        }
    }

    struct QuickInsertOrigin {
        let device: CardFootLine.Device
        let peerDeviceNames: [String: String]
        let catalogColors: [String: String]
    }

    /// A card's app and color outside Pesto, as the library's card draws them (ADR 0013): the clip's own sampled
    /// color, else the one a Mac's catalog gave its app.
    nonisolated static func sourceAppLook(of item: ClipboardItem, catalogColors: [String: String]) -> SourceAppLook {
        let own = item.sourceAppLook
        guard own.colorHex == nil, let bundleID = own.bundleID else { return own }
        return SourceAppLook(bundleID: bundleID, colorHex: catalogColors[bundleID])
    }

    /// An app's icon from the catalog the Macs wrote; an iPhone resolves none of its own.
    func appIcon(_ bundleID: String) -> Data? {
        sourceApps.entry(for: bundleID)?.icon
    }

    /// Schedules an off-main rebuild through the single `writeQuickInsertAsync()` pipeline, while enforcing lock,
    /// key-recovery, and disabled states synchronously before returning (ADR 0022).
    func writeQuickInsert() {
        _ = startQuickInsertWrite()
    }

    /// Removes deleted or expired clips from disk immediately without rebuilding the full store on the main actor,
    /// then schedules a full off-main rebuild so replacements can backfill.
    func removeClipsFromQuickInsert(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        narrowQuickInsert { ($0.removing(entryIDs: ids), ids) }
    }

    /// A clip the person just covered leaves at once, as a deleted one does.
    func removeCoveredFromQuickInsert(_ items: [ClipboardItem]) {
        removeClipsFromQuickInsert(ids: Set(items.filter(\.isAlwaysCovered).map(\.id)))
    }

    /// Removes a newly locked collection and every clip belonging to it from disk immediately (even when the
    /// collection is not listed as a keyboard chip), then schedules a debounced full backfill.
    func removeCollectionFromQuickInsert(collectionID: UUID, clipIDs: Set<UUID> = []) {
        narrowQuickInsert { set in
            let listed = set.collections.first { $0.id == collectionID }?.entryIDs ?? []
            let dropped = Set(listed).union(clipIDs)
            let stripped = set.removing(collectionID: collectionID).removing(entryIDs: dropped)
            return (stripped, dropped)
        }
    }

    private func narrowQuickInsert(_ narrowed: (QuickInsertSet) -> (set: QuickInsertSet, removedIDs: Set<UUID>)) {
        guard keyRecoveryState == nil else { return }
        quickInsertRewrite?.cancel()
        quickInsertRewrite = nil
        guard let target = quickInsert else { return }
        _ = isHistoryLockedNow()
        if historyLock.holdsOutsideSurfaces, target.isEnabled() { return emptyQuickInsert() }
        guard target.isEnabled(), historyContainer != nil else {
            if target.file.exists { removeQuickInsert() }
            return
        }
        if let cached = lastQuickInsertSet {
            let (filtered, removedIDs) = narrowed(cached)
            writeFilteredQuickInsert(filtered, target: target, removedIDs: removedIDs)
        } else {
            emptyQuickInsert()
        }
        // Privacy/deletion strip is already on disk; debounce only the non-destructive backfill (I3/E1).
        scheduleQuickInsertBackfill()
    }

    private func writeFilteredQuickInsert(
        _ filtered: QuickInsertSet,
        target: QuickInsertTarget,
        removedIDs: Set<UUID>
    ) {
        quickInsertGeneration &+= 1
        quickInsertWrites?.cancel()
        quickInsertPictures?.cancel()
        do {
            let key = try target.keys.loadOrCreate()
            try target.file.write(filtered, with: key)
            lastQuickInsertSet = filtered
            for id in removedIDs {
                target.removeSidecars(id: id)
            }
            Self.postQuickInsertUpdatedNotification()
        } catch {
            Self.quickInsertLogger
                .error("Quick-insert fast removal failed: \(error.localizedDescription, privacy: .public)")
            emptyQuickInsert()
        }
    }

    /// Clear History: nothing it removed may stay insertable, so the set is emptied before anything is chosen again.
    /// When locked, writes a locked set so the keyboard and AutoFill show "Locked" instead of "No clips".
    func emptyQuickInsert() {
        quickInsertRewrite?.cancel()
        quickInsertRewrite = nil
        quickInsertNeedsWrite = false
        quickInsertGeneration &+= 1
        let expectedGeneration = quickInsertGeneration
        lastQuickInsertSet = nil
        quickInsertTextCache.removeAll()
        guard let target = quickInsert, target.isEnabled() else { return }
        // What the keyboard saved and still shows is history too: cleared with it, and hidden under the lock.
        target.additions.remove()
        target.removeSidecars()
        do {
            let options = target.options()
            // Locked or emptied, the keyboard still saves copies as the person chose; it only shows none of them.
            let replacement = (historyLock.holdsOutsideSurfaces
                ? QuickInsertSet.locked(accent: options.accent, keyboardSize: options.keyboardSize)
                : .empty(accent: options.accent, keyboardSize: options.keyboardSize))
                .withCapture(options.keyboardCapture)
            try target.file.write(replacement, with: target.keys.loadOrCreate())
        } catch {
            Self.quickInsertLogger
                .error("The AutoFill set was not emptied: \(error.localizedDescription, privacy: .public)")
            target.file.remove()
        }
        Self.postQuickInsertUpdatedNotification()
        scheduleSidecarCleanupAfterInFlight(target: target, expectedGeneration: expectedGeneration)
    }

    func removeQuickInsert() {
        quickInsertRewrite?.cancel()
        quickInsertRewrite = nil
        quickInsertNeedsWrite = false
        quickInsertGeneration &+= 1
        let expectedGeneration = quickInsertGeneration
        lastQuickInsertSet = nil
        quickInsertTextCache.removeAll()
        guard let target = quickInsert else { return }
        target.file.remove()
        target.additions.remove()
        target.removeSidecars()
        target.keys.remove()
        Self.postQuickInsertUpdatedNotification()
        scheduleSidecarCleanupAfterInFlight(target: target, expectedGeneration: expectedGeneration)
    }

    private func scheduleSidecarCleanupAfterInFlight(target: QuickInsertTarget, expectedGeneration: UInt64) {
        let inFlight = [quickInsertWrites, quickInsertPictures].compactMap(\.self)
        guard !inFlight.isEmpty else { return }
        inFlight.forEach { $0.cancel() }
        quickInsertPicturesUse = nil
        Task { [weak self] in
            for write in inFlight {
                await write.value
            }
            guard let self, self.quickInsertGeneration == expectedGeneration else { return }
            target.removeSidecars()
        }
    }
}
