// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

extension StorageService {
    /// The longest a copy kept from an allowed password manager stays in the history, whatever its allowance.
    static let concealedClipLifetime: TimeInterval = 86_400

    /// A kept copy goes when the allowance that let it in ends, and never later than a day after it was copied.
    static func concealedExpiry(timestamp: Date, allowanceEnd: Date?) -> Date {
        let cap = timestamp.addingTimeInterval(concealedClipLifetime)
        return allowanceEnd.map { min($0, cap) } ?? cap
    }

    private func liveCollectionIDs() throws -> Set<UUID> {
        try Set(modelContext.fetch(FetchDescriptor<Pinboard>()).map(\.id))
    }

    func retentionSnapshot(expiringBefore: Date) throws -> RetentionSnapshot {
        let liveIDs = try liveCollectionIDs()
        let candidateDescriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { !$0.isPinned },
            sortBy: [SortDescriptor(\.timestamp, order: .forward)]
        )
        // A clip whose collection was deleted (locally for Undo or via sync) is treated as unfiled.
        let candidates = try modelContext.fetch(candidateDescriptor).filter { item in
            item.collectionID.map { !liveIDs.contains($0) } ?? true
        }
        return try RetentionSnapshot(
            candidates: candidates.map { ($0.id, $0.timestamp, $0.byteSize) },
            expired: clipsWithTimedExpiry().compactMap { item in
                guard let expiry = item.timedExpiry, expiry <= expiringBefore else { return nil }
                return item.id
            }
        )
    }

    func applyRetention(at now: Date, choosing: @Sendable (RetentionSnapshot) -> [UUID]) throws -> Int {
        let ids = try choosing(retentionSnapshot(expiringBefore: now))
        guard !ids.isEmpty else { return 0 }
        return try deleteItems(ids: ids, reason: .retention)
    }

    private func clipsWithTimedExpiry() throws -> [ClipboardItem] {
        try modelContext.fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { !$0.isPinned && $0.expiresAt != nil }
        ))
    }

    /// Non-pinned items the range covers: everything from its start until now (all of it for `.all`).
    /// Clips whose collection no longer exists are treated as unfiled, matching `isUnfiled`.
    private func nonPinnedItems(in range: ClearRange, now: Date) throws -> [ClipboardItem] {
        let liveIDs = try liveCollectionIDs()
        let descriptor: FetchDescriptor<ClipboardItem> = if let start = range.start(now: now) {
            FetchDescriptor(predicate: #Predicate { !$0.isPinned && $0.timestamp >= start })
        } else {
            FetchDescriptor(predicate: #Predicate { !$0.isPinned })
        }
        return try modelContext.fetch(descriptor).filter { item in
            item.collectionID.map { !liveIDs.contains($0) } ?? true
        }
    }

    /// The clips a clear leaves alone: pinned, or in a collection that still exists.
    func clipsClearKeeps(among items: [ClipboardItem]) throws -> [ClipboardItem] {
        guard !items.isEmpty else { return [] }
        let liveIDs = try liveCollectionIDs()
        return items.filter { $0.isPinned || $0.collectionID.map(liveIDs.contains) ?? false }
    }
}

public extension StorageService {
    /// Removes due deadlines in the same actor turn as their fetch and returns the next deadline.
    func pruneTimedExpirations(at now: Date) throws -> Date? {
        let scheduled = try clipsWithTimedExpiry().compactMap { item in
            item.timedExpiry.map { (id: item.id, date: $0) }
        }
        let due = scheduled.filter { $0.date <= now }.map(\.id)
        if !due.isEmpty { try deleteItems(ids: due, reason: .retention) }
        return scheduled.lazy.map(\.date).filter { $0 > now }.min()
    }

    func clipCount() throws -> Int {
        try modelContext.fetchCount(FetchDescriptor<ClipboardItem>())
    }

    func nonPinnedCount(in range: ClearRange, now: Date = .now) throws -> Int {
        try nonPinnedItems(in: range, now: now).count
    }

    /// With `clearsSyncedDevices` the other devices in this sync drop the same clips (ADR 0017); the lock's and quit's
    /// own clearing stays on this device.
    @discardableResult
    func clearNonPinned(
        in range: ClearRange, now: Date = .now, clearsSyncedDevices: Bool = false
    ) throws
    -> [UUID] {
        historyWipeGeneration &+= 1
        let items = try nonPinnedItems(in: range, now: now)
        let ids = items.map(\.id)
        cancelBackgroundTasks(for: ids)
        undoHistory.clear()
        do {
            if clearsSyncedDevices { try recordClearedTombstones(for: items) }
        } catch {
            // Deletions left pending would go out with the next save, for clips that are still here.
            modelContext.rollback()
            throw error
        }
        try StoreMutationGate.withWriteLock(for: modelContainer) {
            items.forEach { modelContext.delete($0) }
            try saveOrRollback()
        }
        for item in ids {
            similarity.remove(item)
            BarcodeDetector.invalidate(id: item)
        }
        StorageCachePurge.clearPlaintextMemos()
        ThumbnailService.clearAll(allowRetry: true)
        linkPreviews.delete(ids: ids)
        recognizedTexts.delete(ids: ids)
        linkPreviewCache.clear()
        lastItemStore.clear()
        searchHistory.clear()
        if range == .all {
            wipeSuggestionLedger?()
        }
        return ids
    }

    /// Removes the unpinned copies kept from allowed password managers: those made by `apps`, or by any built-in app
    /// when `apps` is nil. An allowance that ended or was revoked takes its copies with it, and none outlives a launch.
    /// A kept copy is a credential, or carries the expiry it was given at ingest (a kept copy that looks like a secret
    /// keeps that category instead), and a burn-after-paste mark is not an expiry.
    @discardableResult
    func removeKeptConcealedCopies(from apps: Set<String>?) throws -> Int {
        // One equality query per app: SQL cannot be generated for an IN over an optional column.
        var candidates: [ClipboardItem] = []
        for app in apps ?? ExclusionRules.defaultExcludedBundleIDs {
            candidates += try modelContext.fetch(FetchDescriptor<ClipboardItem>(
                predicate: #Predicate { !$0.isPinned && $0.sourceBundleID == app }
            ))
        }
        var doomed = candidates.filter { item in
            item.isKeptConcealedCopy || item.expiresAt.map { $0 != .distantPast } ?? false
        }
        // Also inspect the small set of unpinned expiring clips so copies whose frontmost app changed within the
        // recent-source window (stored via `metadata.concealedSourceBundleID`) or that matched a specific secret
        // category are removed on Stop and at launch.
        let expiring = try modelContext.fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { !$0.isPinned && $0.expiresAt != nil }
        ))
        var known = Set(doomed.map(\.id))
        for item in expiring where !known.contains(item.id) && item.isKeptConcealedCopy {
            let matchesApp = apps == nil
                || item.sourceBundleID.map { apps?.contains($0) == true } == true
                || item.metadata.concealedSourceBundleID.map { apps?.contains($0) == true } == true
            if matchesApp {
                doomed.append(item)
                known.insert(item.id)
            }
        }
        if apps == nil {
            let credential = SensitivityCategory.credential.rawValue
            let credentials = try modelContext.fetch(FetchDescriptor<ClipboardItem>(
                predicate: #Predicate { !$0.isPinned && $0.sensitivityRaw == credential }
            ))
            doomed += credentials.filter { !known.contains($0.id) }
        }
        guard !doomed.isEmpty else { return 0 }
        return try deleteItems(ids: doomed.map(\.id), reason: .retention)
    }
}
