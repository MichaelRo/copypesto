// SPDX-License-Identifier: MIT
import Foundation
import os
import SwiftData

public extension StorageService {
    /// The last-item file is readable without the lock, so it is not written while the lock or content cover is on.
    func mirrorToLastItemFile(_ item: ClipboardItem) {
        if AppDefaults.store.value(for: Setting.biometricLockEnabled) || isContentCovered {
            lastItemStore.clear()
        } else if keepsOutOfLastItemFile(item) {
            lastItemStore.clear(ifItemID: item.id)
        } else if item.sensitivityRaw == nil {
            lastItemStore.write(
                id: item.id,
                preview: item.displayPreviewText,
                type: item.typeRaw,
                timestamp: item.timestamp,
                sourceApp: item.sourceAppName
            )
        }
    }

    func updateRules(_ rules: ClipboardRules) {
        self.rules = rules
    }

    func setContentCovered(_ covered: Bool) {
        isContentCovered = covered
        if covered { lastItemStore.clear() }
    }

    private static let privacyLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "Privacy")

    func privacySnapshot(folder: URL = AppPaths.supportDirectory) async throws -> PrivacySnapshot {
        let clips = try modelContext.fetchCount(FetchDescriptor<ClipboardItem>())
        let pinned = try modelContext.fetchCount(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.isPinned }))
        let masked = try modelContext.fetchCount(
            FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.sensitivityRaw != nil })
        )
        var oldestQuery = FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.timestamp)])
        oldestQuery.fetchLimit = 1
        let oldest = try modelContext.fetch(oldestQuery).first?.timestamp
        return await PrivacySnapshot(
            clipCount: clips, pinnedCount: pinned, maskedSecretCount: masked, oldest: oldest,
            bytesOnDisk: Task.detached { StorageFootprint.allocatedBytes(in: folder) }.value
        )
    }

    /// The panic button: every clip, pinned ones included, and every collection, with the copies kept elsewhere (link
    /// pictures, the last-item file, the decrypted preview cache). Then the install key is replaced: deleting a row
    /// leaves
    /// its sealed bytes in SQLite's freed pages and write-ahead log until they are reused (measured, see
    /// `ClearEverythingResidueTests`), and without the old key they cannot be opened. If the key cannot be replaced the
    /// clips are still gone; the failure is logged and the old key stays. Returns how many clips were removed.
    @discardableResult
    func clearEverything() throws -> Int {
        historyWipeGeneration &+= 1
        undoHistory.clear()
        let ids = try modelContext.fetch(FetchDescriptor<ClipboardItem>()).map(\.id)
        try deleteItems(ids: ids, reason: .clear)
        try modelContext.fetch(FetchDescriptor<Pinboard>()).forEach(modelContext.delete)
        // Strip stored hashes from existing tombstones before key rotation: UUIDs remain so backup restores keep
        // intentional deletions gone, while zero pre-wipe content hashes survive under the new key.
        for row in try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>()) {
            row.clearStoredHashes()
        }
        try saveOrRollback()
        linkPreviews.deleteAll()
        linkPreviewCache.clear()
        StorageCachePurge.clearPlaintextMemos()
        BarcodeDetector.clearCache()
        ThumbnailService.clearAll()
        recognizedTexts.deleteAll()
        lastItemStore.clear()
        ExceptionRecorder.clear(in: AppPaths.supportDirectory)
        searchHistory.clear()
        AppDefaults.store.removeObject(forKey: SearchHistory.defaultsKey)
        wipeSuggestionLedger?()
        learnedRules.reset()
        do {
            try keyRotator()
        } catch {
            Self.privacyLogger
                .error("Clear Everything could not replace the key: \(error.localizedDescription, privacy: .public)")
        }
        return ids.count
    }
}

extension StorageService {
    func checkHistoryWipe(_ generation: UInt64) throws {
        guard generation == historyWipeGeneration else { throw CancellationError() }
    }
}
