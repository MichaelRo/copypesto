// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore
import PestoCoreNetworking
import SwiftData

/// What the library does to clips. Every change goes through Core's one path for it, so it is saved with a rollback,
/// remembered for Undo where ADR 0008 says so, and reported when it fails.
extension MobileAppState {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "MobileLibrary")

    var undoHistory: UndoHistory? {
        storageService?.undoHistory
    }

    func clipEditor(context: ModelContext) -> ClipEditor {
        ClipEditor(
            context: context, historyStore: historyStore, report: { [self] in report($0, $1) }, didEdit: {},
            undoHistory: undoHistory, learnedRules: storageService?.learnedRules,
            isLocked: { [self] in isHistoryLockedNow() }
        )
    }

    func collectionStore(context: ModelContext) -> CollectionStore {
        CollectionStore(
            context: context, undoHistory: undoHistory, isLocked: { [self] in isHistoryLockedNow() }
        )
    }

    func report(_ failure: String.LocalizationValue, _ body: () throws -> Void) {
        do {
            try body()
        } catch {
            Self.logger.error("Library action failed: \(error.localizedDescription, privacy: .public)")
            tell(Self.message(for: error, failure), isProblem: true)
        }
    }

    func reportAsync(_ failure: String.LocalizationValue, _ body: () async throws -> Void) async {
        do {
            try await body()
        } catch {
            Self.logger.error("Library action failed: \(error.localizedDescription, privacy: .public)")
            tell(Self.message(for: error, failure), isProblem: true)
        }
    }

    private static func message(for error: any Error, _ failure: String.LocalizationValue) -> String {
        error is HistoryLockedError ? error.localizedDescription : String(localized: failure)
    }

    /// The service for a change the person asks for: nil while the history is locked, so nothing happens. What is
    /// captured or handed to Pesto goes on behind the lock with `storageService`.
    var unlockedStorage: StorageService? {
        isHistoryLockedNow() ? nil : storageService
    }

    func tell(_ text: String, isProblem: Bool = false) {
        notice = Notice(text: text, isProblem: isProblem)
        noticeDismissal?.cancel()
        noticeDismissal = Task { [weak self] in
            try? await Task.sleep(for: Self.noticeDuration)
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    func resolvedDefaultPasteCollectionID(defaults: UserDefaults = AppDefaults.store) -> UUID? {
        let raw = defaults.value(for: Setting.defaultPasteCollectionID)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = UUID(uuidString: raw), let context = historyContainer?.mainContext else { return nil }
        var descriptor = FetchDescriptor<Pinboard>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let board = try? context.fetch(descriptor).first, !board.isSmart else { return nil }
        return id
    }

    /// Adds what the person handed Pesto. A copy over the size limit is refused by ingest, and the refusal is shown.
    @discardableResult
    func add(
        _ capture: PasteboardCapture?,
        into collectionID: UUID? = nil,
        assignCollectionOnlyIfUnfiled: Bool = false,
        reportEmpty: Bool = true,
        keepsSameText: Bool = false,
        bumpsExistingDuplicate: Bool = true
    ) async
    -> Bool {
        guard let service = storageService else { return false }
        guard let capture else {
            if reportEmpty {
                tell(String(localized: "There was nothing Pesto can keep."), isProblem: true)
            }
            return false
        }
        do {
            try await service.ingest(
                capture, bumpsExistingDuplicate: bumpsExistingDuplicate, keepsSameText: keepsSameText,
                collectionID: collectionID, assignCollectionOnlyIfUnfiled: assignCollectionOnlyIfUnfiled
            )
            explicitAddRevision &+= 1
            return true
        } catch let refusal as MediaAdmissionError {
            if reportEmpty { tell(refusal.localizedDescription, isProblem: true) }
            return false
        } catch let refusal as ClipSizePolicy.TooLarge {
            tell(refusal.message, isProblem: true)
        } catch {
            Self.logger.error("Adding a clip failed: \(error.localizedDescription, privacy: .public)")
            tell(String(localized: "Couldn\u{2019}t add the clip."), isProblem: true)
        }
        return false
    }

    /// What the Paste button or a drop delivered.
    @discardableResult
    func add(
        from providers: [NSItemProvider], method: CaptureMethod, pasteboardTypes: [String] = [],
        into collectionID: UUID? = nil,
        assignCollectionOnlyIfUnfiled: Bool = false,
        reportEmpty: Bool = true
    ) async
    -> Bool {
        guard !ItemProviderCapture.isConcealed(providers, pasteboardTypes: pasteboardTypes) else { return false }
        let isRemote = KeyboardCapture.isFromAnotherDevice(
            types: pasteboardTypes + providers.flatMap(\.registeredTypeIdentifiers)
        )
        do {
            let captured = try await ItemProviderCapture.capture(from: providers, pasteboardTypes: pasteboardTypes)?
                .with(captureMethod: method).with(isRemote: isRemote)
            guard !isHistoryLockedNow() else { return false }
            let added = await add(
                captured,
                into: collectionID,
                assignCollectionOnlyIfUnfiled: assignCollectionOnlyIfUnfiled,
                reportEmpty: reportEmpty
            )
            if added, let kind = UsageEvidence.kind(forAddedBy: method) {
                UsageEvidenceStore().record(kind)
                noteCopyAddedByHand()
            }
            return added
        } catch {
            Self.logger.error("Reading a paste or drop failed: \(error.localizedDescription, privacy: .public)")
            if reportEmpty {
                tell(String(localized: "Couldn\u{2019}t read what was pasted."), isProblem: true)
            }
            return false
        }
    }

    func delete(_ ids: [UUID]) async {
        guard let service = unlockedStorage, !ids.isEmpty else { return }
        let mark = service.undoHistory.recordedCount
        await reportAsync("Couldn\u{2019}t delete the clip.") {
            try await service.deleteItems(ids: ids, reason: .user)
            ids.forEach(secretReveal.hide)
            offerUndo(since: mark)
            // Deleted clips leave AutoFill/keyboard and widgets immediately (0 ms strip) with debounced backfill (I3).
            let removed = Set(ids)
            removeClipsFromQuickInsert(ids: removed)
            narrowWidget(removingClipIDs: removed)
            if let sync, sync.isEnabled {
                Task { await sync.syncNow() }
            }
        }
    }

    func offerUndo(since recordedCount: Int, note: String? = nil) {
        guard let history = undoHistory, history.recordedCount > recordedCount,
              let label = history.undoLabel else { return }
        undoOffer = label
        undoOfferNote = note
        undoOfferDismissal?.cancel()
        undoOfferDismissal = Task { [weak self] in
            try? await Task.sleep(for: Self.undoOfferDuration)
            guard !Task.isCancelled else { return }
            self?.undoOffer = nil
            self?.undoOfferNote = nil
        }
    }

    func dismissUndoOffer() {
        undoOfferDismissal?.cancel()
        undoOfferDismissal = nil
        undoOffer = nil
        undoOfferNote = nil
    }

    func undo() async {
        guard !isHistoryLockedNow(), let service = storageService else { return }
        dismissUndoOffer()
        // A clip whose text or secrecy the undo puts back is redrawn once the change reaches this context.
        let replaced = service.undoHistory.undoReplacedClipIDs.compactMap { historyStore?.item(for: $0) }
            .map { ($0, TextArrival.drawnKey(of: $0)) }
        var undone = false
        await reportAsync("Couldn\u{2019}t undo.") {
            try await service.undo()
            undone = true
        }
        if undone {
            await drawAgain(replaced)
        }
    }

    func togglePin(_ id: UUID) async {
        guard let service = unlockedStorage else { return }
        var pinned = false
        await reportAsync("Couldn\u{2019}t save the change.") {
            pinned = try await service.togglePinned(id: id) == true
        }
        if pinned { clipWasKept() }
    }

    func setPinned(_ ids: [UUID], pinned: Bool) async {
        guard let service = unlockedStorage, !ids.isEmpty else { return }
        let mark = service.undoHistory.recordedCount
        await reportAsync("Couldn\u{2019}t save the change.") {
            try await service.setPinned(ids: ids, pinned: pinned)
            offerUndo(since: mark)
        }
        if pinned { clipWasKept() }
    }

    /// A clip may be copied only while the history is unlocked, before expiry, and when its collection is open if
    /// locked.
    func canCopy(_ item: ClipboardItem) -> Bool {
        guard !isHistoryLockedNow(), canUseBeforeExpiry(item) else { return false }
        let lock = secretReveal.collectionLock(locked: AppDefaults.store.value(for: Setting.lockedCollections))
        return lock.admits(collectionID: item.collectionID, in: item.collectionID)
    }

    /// Secrets and clips whose sensitivity check has not finished stay local-only and expire from the clipboard.
    static func isProtectedClipboardWrite(for item: ClipboardItem) -> Bool {
        item.sensitivityRaw != nil || item.analysisPending
    }

    /// Copies the clip's real content (a secret too, without showing it) and moves the clip to the front, as a copy
    /// from the Mac's shelf does. A secret stays on this device and leaves the clipboard after two minutes.
    @discardableResult
    func copyAsync(_ item: ClipboardItem) async -> Bool {
        guard canCopy(item) else { return false }
        let content: ClipContent? = if let container = historyContainer, item.type == .image || item.byteSize > 32_768 {
            await ClipContent.load(itemID: item.id, container: container)
        } else {
            HangDiagnostics.measure("clipContentSync") { ClipContent.of(item) }
        }
        guard canCopy(item) else { return false }
        guard let content else {
            tell(Self.noContentNotice(for: item), isProblem: true)
            return false
        }
        return await finishCopyAsync(item, content: content)
    }

    static func noContentNotice(for item: ClipboardItem) -> String {
        guard item.type == .file else { return String(localized: "Couldn\u{2019}t open the clip.") }
        return item.isRemote
            ? String(localized: "The file is on the device you copied it on. Pesto has only its name here.")
            : String(localized: "Pesto keeps this file\u{2019}s name, not the file.")
    }

    @discardableResult
    func copyJoined(_ items: [ClipboardItem]) -> Bool {
        guard !isHistoryLockedNow() else { return false }
        let textual = items.filter { ($0.type == .text || $0.type == .code) && canCopy($0) }
        guard let joined = HangDiagnostics.measure("copyJoined", operation: { ClipJoin.join(textual) }) else {
            return false
        }
        HangDiagnostics.measure("clipboardWrite") {
            MobileClipboard.write(.text(joined.text), protected: joined.isProtected)
            lastClipCopyAt = clock()
        }
        noteCopiedBatch(textual)
        if joined.leftOut > 0 {
            let notice = String(localized: "Copy takes up to 10 MB of text. The first clips you selected were copied.")
            tell(notice)
            Announcer.announce(notice)
        } else {
            let copied = String(localized: "Copied")
            tell(copied)
            Announcer.announce(copied)
        }
        return true
    }

    @discardableResult
    func copy(_ item: ClipboardItem) -> Bool {
        guard canCopy(item) else { return false }
        guard let content = ClipContent.of(item) else {
            tell(Self.noContentNotice(for: item), isProblem: true)
            return false
        }
        if let text = content.plainText, let request = SnippetFillRequest.make(for: item, text: text, at: clock()) {
            switch request {
            case let .ask(request):
                pendingFill = request
                return false
            case let .copy(expanded):
                return finishCopy(item, content: .text(expanded))
            }
        }
        return finishCopy(item, content: content)
    }

    func finishCopy(_ item: ClipboardItem, content: ClipContent) -> Bool {
        guard canCopy(item) else { return false }
        HangDiagnostics.measure("clipboardWrite") {
            MobileClipboard.write(content, protected: Self.isProtectedClipboardWrite(for: item))
            lastClipCopyAt = clock()
        }
        var saved = true
        if let context = item.modelContext {
            item.notePasted(at: clock())
            saved = false
            report("Couldn\u{2019}t save the change.") {
                try HangDiagnostics.measure("copySave") { try saveChanges(context) }
                saved = true
            }
        }
        if saved { tell(String(localized: "Copied")) }
        return true
    }

    private func finishCopyAsync(_ item: ClipboardItem, content: ClipContent) async -> Bool {
        guard canCopy(item) else { return false }
        let resolved: ClipContent
        if let text = content.plainText, let request = SnippetFillRequest.make(for: item, text: text, at: clock()) {
            switch request {
            case let .ask(request):
                pendingFill = request
                return false
            case let .copy(expanded):
                resolved = .text(expanded)
            }
        } else {
            resolved = content
        }
        await Task.yield()
        guard canCopy(item) else { return false }
        HangDiagnostics.measure("clipboardWrite") {
            MobileClipboard.write(resolved, protected: Self.isProtectedClipboardWrite(for: item))
            lastClipCopyAt = clock()
        }
        tell(String(localized: "Copied"))
        await Task.yield()
        if let context = item.modelContext {
            item.notePasted(at: clock())
            report("Couldn\u{2019}t save the change.") {
                try HangDiagnostics.measure("copySave") { try saveChanges(context) }
            }
        }
        return true
    }

    /// Bumps timestamps of multi-selected clips copied together (D8) in selection order.
    private func noteCopiedBatch(_ items: [ClipboardItem]) {
        guard !items.isEmpty else { return }
        let baseDate = clock()
        if let service = storageService {
            let ids = items.map(\.id)
            Task { [weak self] in
                do {
                    try await service.noteUsedBatch(ids: ids, countPaste: true, baseDate: baseDate)
                } catch {
                    let message = error.localizedDescription
                    Self.logger.error("Couldn\u{2019}t update joined timestamps: \(message, privacy: .public)")
                    self?.tell(String(localized: "Couldn\u{2019}t save the change."), isProblem: true)
                }
            }
            return
        }
        guard let context = items.first?.modelContext else { return }
        for (offset, item) in items.enumerated() {
            item.notePasted(at: baseDate.addingTimeInterval(-Double(offset) * 0.001))
        }
        report("Couldn\u{2019}t save the change.") { try saveChanges(context) }
    }

    func moveToCollection(_ item: ClipboardItem, collectionID: UUID?) {
        moveToCollection([item], collectionID: collectionID)
    }

    func moveToCollection(_ items: [ClipboardItem], collectionID: UUID?) {
        guard let context = items.first?.modelContext, !items.isEmpty else { return }
        let moving = items.filter { $0.collectionID != collectionID }
        guard !moving.isEmpty else { return }
        let orders: [Int?] = if let collectionID {
            CollectionOrder.ordersForNewlyAdded(
                count: moving.count, into: collectionID, in: context, excluding: Set(moving.map(\.id))
            )
        } else {
            Array(repeating: nil, count: moving.count)
        }
        let orderByID = Dictionary(uniqueKeysWithValues: zip(moving.map(\.id), orders))
        clipEditor(context: context).edit(moving) {
            $0.collectionID = collectionID
            $0.collectionOrder = orderByID[$0.id].flatMap(\.self)
        }
    }

    /// One Undo step for every clip marked together (ADR 0015); `nil` removes the mark.
    func setMark(_ mark: ClipMark?, on items: [ClipboardItem]) {
        guard let context = items.first?.modelContext else { return }
        let changing = items.filter { $0.mark != mark }
        guard !changing.isEmpty else { return }
        clipEditor(context: context).edit(changing) { $0.mark = mark }
    }

    /// Mark as Sensitive or Not Sensitive on several clips: one Undo step (ADR 0003).
    func setSensitive(_ items: [ClipboardItem], to sensitive: Bool) {
        guard let context = items.first?.modelContext else { return }
        clipEditor(context: context).setSensitive(items, to: sensitive)
        removeCoveredFromOutsideSurfaces(items)
    }

    func alwaysCoverClips(fromAppOf item: ClipboardItem) {
        guard let context = item.modelContext else { return }
        clipEditor(context: context).alwaysCoverClips(fromAppOf: item)
        removeCoveredFromOutsideSurfaces([item])
    }

    func toggleSensitive(_ item: ClipboardItem) {
        guard let context = item.modelContext else { return }
        clipEditor(context: context).toggleSensitive(item)
        removeCoveredFromOutsideSurfaces([item])
    }

    private func removeCoveredFromOutsideSurfaces(_ items: [ClipboardItem]) {
        let coveredIDs = Set(items.filter(\.isAlwaysCovered).map(\.id))
        guard !coveredIDs.isEmpty else { return }
        for id in coveredIDs {
            ThumbnailCache.shared.remove(for: id)
        }
        removeClipsFromQuickInsert(ids: coveredIDs)
        narrowWidget(removingClipIDs: coveredIDs)
    }

    func moveCollection(_ board: Pinboard, direction: Int, among collections: [Pinboard]) {
        guard let context = board.modelContext,
              let currentIndex = collections.firstIndex(where: { $0.id == board.id }) else { return }
        let targetIndex = currentIndex + direction
        guard collections.indices.contains(targetIndex) else { return }
        let order = CollectionReorder.order(collections.map(\.id), moving: board.id, toIndex: targetIndex)
        let byID = Dictionary(collections.map { ($0.id, $0) }) { first, _ in first }
        report("Couldn\u{2019}t reorder collections.") {
            try collectionStore(context: context).edit(.reorder, collections) {
                for (offset, id) in order.enumerated() {
                    byID[id]?.sortOrder = offset
                }
            }
        }
    }

    func addCollection(named name: String, existing: [Pinboard]) -> Pinboard? {
        var draft = CollectionDraft.new(existing: existing)
        draft.name = name
        return addCollection(draft, existing: existing)
    }

    /// Adds a collection, and with `moving` files those clips in it, as one Undo step. A smart collection takes none.
    func addCollection(_ draft: CollectionDraft, existing: [Pinboard], moving: [ClipboardItem] = []) -> Pinboard? {
        guard let context = historyContainer?.mainContext else { return nil }
        let mark = undoHistory?.recordedCount ?? 0
        defer { if !moving.isEmpty { offerUndo(since: mark) } }
        let name = draft.trimmedName
        var added: Pinboard?
        report("Couldn\u{2019}t add the collection.") {
            let board = try Pinboard(
                name: CollectionNaming.uniqueName(
                    name.isEmpty ? CollectionNaming.defaultName : name, existing: existing.map(\.name)
                ),
                symbolName: draft.symbol,
                colorHex: draft.colorHex,
                sortOrder: (existing.map(\.sortOrder).max() ?? -1) + 1,
                isSmart: draft.isSmart,
                smartPredicateData: draft.isSmart ? draft.rules?.encoded() : nil
            )
            if moving.isEmpty || draft.isSmart {
                try collectionStore(context: context).insert(.create, [board])
            } else {
                try collectionStore(context: context).create(board, moving: moving)
                clipEditor(context: context).refresh(moving)
            }
            added = board
        }
        return added
    }

    func renameCollection(_ board: Pinboard, to name: String, existing: [Pinboard]) {
        var draft = CollectionDraft(board)
        draft.name = name
        updateCollection(board, to: draft, existing: existing)
    }

    /// Name, icon and color in one change, which one Undo takes back.
    func updateCollection(_ board: Pinboard, to draft: CollectionDraft, existing: [Pinboard]) {
        guard let context = board.modelContext, draft.differs(from: board) else { return }
        let name = draft.trimmedName
        let others = existing.filter { $0.id != board.id }.map(\.name)
        let unique = name.isEmpty || name == board.name ? board.name : CollectionNaming.uniqueName(
            name,
            existing: others
        )
        report("Couldn\u{2019}t save the collection.") {
            let rules = try board.isSmart && draft.isSmart && draft.rulesDiffer(from: board) ? draft.rules?
                .encoded() : nil
            try collectionStore(context: context).edit(.edit, [board]) {
                board.name = unique
                board.symbolName = draft.symbol
                board.colorHex = draft.colorHex
                if let rules { board.smartPredicateData = rules }
            }
        }
    }

    func deleteCollection(_ id: UUID) async {
        guard let service = unlockedStorage,
              await confirmsLockedCollectionAction(id, reason: Self.deleteLockedReason),
              !isHistoryLockedNow() else { return }
        let mark = service.undoHistory.recordedCount
        await reportAsync("Couldn\u{2019}t delete the collection.") {
            try await service.deleteCollection(id: id)
            offerUndo(since: mark)
        }
    }

    func nonPinnedCount() async -> Int {
        guard let service = storageService else { return 0 }
        return await (try? service.nonPinnedCount(in: .all)) ?? 0
    }

    /// Clear History: every clip that is not pinned, for good. `clearNonPinned` also empties Undo (ADR 0008).
    func clearHistory() async {
        guard let service = unlockedStorage else { return }
        dismissUndoOffer()
        cancelPendingTextArrivals()
        ShareFile.removeAll()
        Self.clearImportStaging()
        secretReveal.hideAll()
        decodedJWT = nil
        closeAI()
        stopSimilarityWork()
        await reportAsync("Couldn\u{2019}t clear the history.") {
            let ids = try await service.clearNonPinned(in: .all, clearsSyncedDevices: true)
            historyStore?.dropSearchText()
            await service.dropSimilarityIndex()
            emptyQuickInsert()
            await emptyWidget()
            removeShareCollections()
            ThumbnailCache.shared.clear()
            CardMedia.clearAnimationCache()
            URLMetadataFetcher.shared.purgeMemoryCache()
            sourceApps.clear()
            tell(String(localized: "Cleared \(ids.count) clips."))
        }
        startSimilarityWork()
    }

    /// Pesto left the foreground: whatever was shown hides again (ADR 0003), and the AutoFill set and the widget's
    /// snapshot are brought up to date before iOS may suspend the app (ADR 0022, ADR 0023).
    func didLeaveForeground() {
        isActivated = false
        if UsageEvidence.countsAsCopiedThenLeft(copiedAt: lastClipCopyAt, leftAt: clock()) {
            UsageEvidenceStore().record(.copiedThenLeft)
            noteCopiedThenLeft()
        }
        lastClipCopyAt = nil
        cancelPendingCollectionImport()
        let now = clock()
        historyLock.didLeaveForeground(at: now)
        if historyLock.locksImmediatelyOnBackground { lockHistory() }
        closeAI()
        if !historyLock.isLocked { pauseSimilarityWork() }
        secretReveal.hideAll()
        decodedJWT = nil
        let expectedExpiry = historyLock.outsideExpiresAt(at: now)
        let expiryMoved = lastQuickInsertSet != nil && lastQuickInsertSet?.expiresAt != expectedExpiry
        let needsQuickInsertFlush = !historyLock.holdsOutsideSurfaces
            && (
                quickInsertNeedsWrite || quickInsertRewrite != nil || lastQuickInsertSet == nil
                    || quickInsertPicturesUse == nil || expiryMoved
            )
        let hold = backgroundWork.hold("Widget snapshot") { [weak self] in self?.quickInsertPictures?.cancel() }
        if needsQuickInsertFlush { startQuickInsertWrite() }
        Task {
            await Task.detached(priority: .utility) { LinkPreviewCache.shared.flush() }.value
            if needsQuickInsertFlush { await quickInsertSettled() }
            await refreshWidgetPresence()
            if needsQuickInsertFlush { await quickInsertPicturesSettled() }
            hold.finish()
        }
    }
}
