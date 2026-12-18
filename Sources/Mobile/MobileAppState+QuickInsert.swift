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
        quickInsertObserver = ModelSaveObserver.observeChanges(in: container) { [weak self] _ in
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
        quickInsertRewrite?.cancel()
        quickInsertRewrite = Task { [weak self] in
            try? await Task.sleep(for: QuickInsertPolicy.rewriteDelay)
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
        await writeQuickInsertAsync()
    }

    func writeQuickInsertAsync() async {
        guard keyRecoveryState == nil else { return }
        quickInsertRewrite?.cancel()
        quickInsertRewrite = nil
        quickInsertGeneration &+= 1
        let expectedGeneration = quickInsertGeneration
        guard let target = quickInsert else { return }
        _ = isHistoryLockedNow()
        if historyLock.holdsOutsideSurfaces, target.isEnabled() { return emptyQuickInsert() }
        guard target.isEnabled(), let container = historyContainer else {
            if target.file.exists { removeQuickInsert() }
            return
        }
        let previous = quickInsertWrites
        let now = clock()
        let expiresAt = historyLock.outsideExpiresAt(at: now)
        let options = target.options()
        let device = CardFootLineView.device
        let peers = peerDeviceNames
        let colors = sourceApps.colorsByBundleID
        let next = Task { [weak self] in
            await previous?.value
            guard let self,
                  self.quickInsertGeneration == expectedGeneration,
                  let currentTarget = quickInsert, currentTarget.isEnabled(),
                  !historyLock.holdsOutsideSurfaces else { return }
            do {
                let set = try await Self.buildQuickInsertSet(
                    container: container, now: now, options: options,
                    origin: QuickInsertOrigin(device: device, peerDeviceNames: peers, catalogColors: colors)
                )
                .withExpiresAt(expiresAt)
                .attachingAppIcons(appIcon)
                guard self.quickInsertGeneration == expectedGeneration,
                      let stillTarget = quickInsert, stillTarget.isEnabled(),
                      !historyLock.holdsOutsideSurfaces else { return }
                let key = try stillTarget.keys.loadOrCreate()
                await Self.syncThumbnailsLoggingFailure(for: set, in: container, store: stillTarget.thumbs, key: key)
                try stillTarget.file.write(set, with: key)
                let gifsStore = stillTarget.gifs
                do {
                    try await Self.syncAnimatedGIFs(for: set, in: container, store: gifsStore, key: key)
                } catch {
                    Self.quickInsertLogger
                        .error("Quick-insert GIFs not synced: \(error.localizedDescription, privacy: .public)")
                    gifsStore.removeAll()
                }
            } catch {
                guard self.quickInsertGeneration == expectedGeneration else { return }
                Self.quickInsertLogger
                    .error("The AutoFill set was not written: \(error.localizedDescription, privacy: .public)")
                currentTarget.file.remove()
                currentTarget.gifs.removeAll()
                currentTarget.thumbs.removeAll()
            }
        }
        quickInsertWrites = next
        await next.value
    }

    @concurrent
    private static func buildQuickInsertSet(
        container: ModelContainer, now: Date, options: QuickInsertSelection.Options, origin: QuickInsertOrigin
    ) async throws
        -> QuickInsertSet
    {
        try QuickInsertSelection.set(
            in: ModelContext(container), now: now, options: options,
            source: {
                CardFootLine.source(
                    CardFootLine.origin(of: $0, peerDeviceNames: origin.peerDeviceNames), device: origin.device
                )
            },
            sourceApp: { sourceAppLook(of: $0, catalogColors: origin.catalogColors) }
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
        let blobs = collectAnimatedGIFs(for: set, in: ModelContext(container))
        try store.sync(blobs: blobs, with: key)
    }

    /// Extracts up to `QuickInsertGIFStore.maxGIFCount` decrypted GIF payloads for animated entries in `set`.
    nonisolated static func collectAnimatedGIFs(
        for set: QuickInsertSet,
        in context: ModelContext
    )
    -> [(id: UUID, data: Data)] {
        var seen = Set<UUID>()
        var ids: [UUID] = []
        for entry in set.entries where entry.isAnimated {
            if seen.insert(entry.id).inserted {
                ids.append(entry.id)
                if ids.count >= QuickInsertGIFStore.maxGIFCount { break }
            }
        }
        guard !ids.isEmpty else { return [] }
        var result: [(id: UUID, data: Data)] = []
        for id in ids {
            var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            if let item = try? context.fetch(descriptor).first,
               let blob = item.blob,
               blob.mimeType == "com.compuserve.gif" || blob.mimeType == "public.gif",
               let data = blob.decryptedData(),
               data.isGIF
            {
                result.append((id: id, data: data))
            }
        }
        return result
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

    /// Writes the set now: the current one with the setting on and a history open, otherwise no file and no key. With
    /// the setting off and no file left, the Keychain is not touched at all.
    func writeQuickInsert() {
        quickInsertRewrite?.cancel()
        quickInsertRewrite = nil
        quickInsertGeneration &+= 1
        guard let target = quickInsert else { return }
        if historyLock.holdsOutsideSurfaces, target.isEnabled() { return emptyQuickInsert() }
        guard target.isEnabled(), let container = historyContainer else {
            if target.file.exists { removeQuickInsert() }
            return
        }
        do {
            // A context of its own reads what the store holds now; the main context's copy of a clip the storage
            // actor just edited (made secret, say) is merged only a moment after the save.
            let now = clock()
            let device = CardFootLineView.device
            let peers = peerDeviceNames
            let colors = sourceApps.colorsByBundleID
            let set = try QuickInsertSelection.set(
                in: ModelContext(container), now: now, options: target.options(),
                source: { CardFootLine.source(CardFootLine.origin(of: $0, peerDeviceNames: peers), device: device) },
                sourceApp: { Self.sourceAppLook(of: $0, catalogColors: colors) }
            )
            .withExpiresAt(historyLock.outsideExpiresAt(at: now))
            .attachingAppIcons(appIcon)
            let key = try target.keys.loadOrCreate()
            Self.syncThumbnailsNow(for: set, in: ModelContext(container), store: target.thumbs, key: key)
            try target.file.write(set, with: key)
            let gifBlobs = Self.collectAnimatedGIFs(for: set, in: ModelContext(container))
            do {
                try target.gifs.sync(blobs: gifBlobs, with: key)
            } catch {
                Self.quickInsertLogger
                    .error("Quick-insert GIFs not synced: \(error.localizedDescription, privacy: .public)")
                target.gifs.removeAll()
            }
        } catch {
            Self.quickInsertLogger
                .error("The AutoFill set was not written: \(error.localizedDescription, privacy: .public)")
            // The old set may hold a clip deleted or made secret since; no set is better than that one.
            target.file.remove()
            target.gifs.removeAll()
            target.thumbs.removeAll()
        }
    }

    /// Clear History: nothing it removed may stay insertable, so the set is emptied before anything is chosen again.
    /// When locked, writes a locked set so the keyboard and AutoFill show "Locked" instead of "No clips".
    func emptyQuickInsert() {
        quickInsertRewrite?.cancel()
        quickInsertRewrite = nil
        quickInsertGeneration &+= 1
        guard let target = quickInsert, target.isEnabled() else { return }
        // What the keyboard saved and still shows is history too: cleared with it, and hidden under the lock.
        target.additions.remove()
        target.gifs.removeAll()
        target.thumbs.removeAll()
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
    }

    func removeQuickInsert() {
        quickInsertRewrite?.cancel()
        quickInsertRewrite = nil
        quickInsertGeneration &+= 1
        guard let target = quickInsert else { return }
        target.file.remove()
        target.additions.remove()
        target.gifs.removeAll()
        target.thumbs.removeAll()
        target.keys.remove()
    }
}
