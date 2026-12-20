// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import os
import SwiftData

private let outboxLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "SyncOutbox")

enum SyncOutboxRow { case item, collection, tombstone }

/// What is waiting to be written to this Mac's log, and which rows to settle once it has been.
public struct SyncOutbox: Sendable {
    /// Records with `sequence` 0; the transport numbers them as it writes the segment.
    public var records: [SyncRecord] = []
    /// Payloads too big for a record, by `blobName`: the transport seals each into a file beside the log.
    public var blobs: [String: Data] = [:]
    var settled: [Settled] = []

    struct Settled {
        var row: SyncOutboxRow
        var id: UUID
        var stamp: String
        var sent = false
        var withdrew: String?
    }

    public var isEmpty: Bool {
        records.isEmpty && settled.isEmpty
    }
}

public extension StorageService {
    /// Payloads up to this size travel inside the log; bigger ones are named files beside it (`blobName`).
    static let inlinePayloadLimit = 256 * 1024

    enum RestampScope {
        /// Everything is sent again (a new key, a first announcement, a new device id). A Mac may only write records
        /// stamped with its own id, so a clip with no stamp or one from another Mac gets a new stamp here, and a clip
        /// this Mac stamped keeps its own: nothing it last changed is overridden.
        case notFrom(deviceID: String)
        /// Clips that hold secrets get a fresh stamp and are sent again: the person changed what may leave this Mac,
        /// and a stamp later than any withdrawal is what lets a clip come back. Everything else is left alone.
        case sensitive
        /// Clips and collections that carry no stamp at all: what a device held before its sync was on and never sent
        /// (a first device before its turn-on stamped the history, ADR 0017). A stamped row is left alone.
        case unstamped
    }

    @discardableResult
    func restampForSync(_ scope: RestampScope, now: Date = .now) async throws -> Int {
        guard let clock = SyncJournal.clock(for: modelContainer) else { return 0 }
        if case .unstamped = scope { return try await stampUnstamped(clock: clock) }
        var count = 0
        func isMine(_ encoded: String?, _ deviceID: String) -> Bool {
            encoded.flatMap(SyncStamp.init(encoded:))?.deviceID == deviceID
        }
        func reassigned(_ encoded: String?, to deviceID: String) -> String {
            if let old = encoded.flatMap(SyncStamp.init(encoded:)) {
                return SyncStamp(wallMillis: old.wallMillis, counter: old.counter, deviceID: deviceID).encoded
            }
            return clock.next().encoded
        }
        try await forEachClip { item in
            switch scope {
            case let .notFrom(deviceID):
                if !isMine(item.changeClock, deviceID) {
                    item.syncFingerprint = item.syncFingerprintValue()
                    item.changeClock = reassigned(item.changeClock, to: deviceID)
                }
            case .sensitive:
                guard item.sensitivityRaw != nil else { return }
                item.syncFingerprint = item.syncFingerprintValue()
                item.changeClock = clock.next().encoded
            case .unstamped:
                return
            }
            item.syncDirty = true
            count += 1
        }
        if case let .notFrom(deviceID) = scope {
            count += try restampCollectionsAndTombstones(deviceID: deviceID, clock: clock, now: now)
        }
        try saveOrRollback()
        return count
    }

    private func restampCollectionsAndTombstones(deviceID: String, clock: SyncClock, now: Date) throws -> Int {
        func isMine(_ encoded: String?) -> Bool {
            encoded.flatMap(SyncStamp.init(encoded:))?.deviceID == deviceID
        }
        func reassigned(_ encoded: String?) -> String {
            if let old = encoded.flatMap(SyncStamp.init(encoded:)) {
                return SyncStamp(wallMillis: old.wallMillis, counter: old.counter, deviceID: deviceID).encoded
            }
            return clock.next().encoded
        }
        var count = 0
        for board in try modelContext.fetch(FetchDescriptor<Pinboard>()) {
            if !isMine(board.changeClock) {
                board.syncFingerprint = board.syncFingerprintValue()
                board.changeClock = reassigned(board.changeClock)
            }
            board.syncDirty = true
            count += 1
        }
        let oldest = now.addingTimeInterval(-Self.tombstoneLifetime)
        for row in try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>()) {
            guard row.changeClock != nil, row.deletedAt > oldest else { continue }
            if !isMine(row.changeClock) {
                row.changeClock = reassigned(row.changeClock)
            }
            row.syncDirty = true
            count += 1
        }
        return count
    }

    private func stampUnstamped(clock: SyncClock) async throws -> Int {
        var count = 0
        // A clip that arrived from another device but lost its stamp (a save between ingest and markApplied failed)
        // is that device's, never this one's to send.
        let unstampedClips = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.changeClock == nil && $0.syncOrigin == nil }
        )
        try await forEachClip(matching: unstampedClips) { item in
            item.syncFingerprint = item.syncFingerprintValue()
            item.changeClock = clock.next().encoded
            item.syncDirty = true
            count += 1
        }
        for board in try modelContext
            .fetch(FetchDescriptor<Pinboard>(predicate: #Predicate { $0.changeClock == nil }))
        {
            board.syncFingerprint = board.syncFingerprintValue()
            board.changeClock = clock.next().encoded
            board.syncDirty = true
            count += 1
        }
        try saveOrRollback()
        return count
    }

    /// Restamps local rows written by `deviceID` whose wall clock sits past `SyncStamp.farAheadLimit` ahead of `now`.
    /// Peers never applied those stamps, so replacing them with current-time stamps lets the device recover.
    @discardableResult
    func repairFarAheadStamps(deviceID: String, now: Date = .now) async throws -> Int {
        guard let clock = SyncJournal.clock(for: modelContainer) else { return 0 }
        let cutoffMillis = SyncStamp.millis(now.addingTimeInterval(SyncStamp.farAheadLimit))
        func isPoisoned(_ encoded: String?) -> Bool {
            guard let stamp = encoded.flatMap(SyncStamp.init(encoded:)) else { return false }
            return stamp.deviceID == deviceID && stamp.wallMillis > cutoffMillis
        }
        var count = 0
        try await forEachClip { item in
            guard isPoisoned(item.changeClock) else { return }
            item.syncFingerprint = item.syncFingerprintValue()
            item.changeClock = clock.next().encoded
            item.syncDirty = true
            count += 1
        }
        for board in try modelContext.fetch(FetchDescriptor<Pinboard>()) where isPoisoned(board.changeClock) {
            board.syncFingerprint = board.syncFingerprintValue()
            board.changeClock = clock.next().encoded
            board.syncDirty = true
            count += 1
        }
        for row in try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>()) where isPoisoned(row.changeClock) {
            row.changeClock = clock.next().encoded
            row.syncDirty = true
            count += 1
        }
        if count > 0 { try saveOrRollback() }
        return count
    }

    /// Builds the records for what changed since the last write. Clips awaiting judgment (`analysisPending`) stay out
    /// of the batch so they never starve ready clips; clips that must stay here are skipped or withdrawn; clips whose
    /// payload is missing or unreadable are settled and logged so they never stall newer copies. Payload bytes are
    /// capped at `maxBytes` (always taking at least one sendable clip) and read through a short-lived `ModelContext`
    /// so faulted blobs are released between batches.
    func buildOutbox(
        includeSensitive: Bool,
        syncKey: SyncKey,
        limit: Int = 200,
        maxBytes: Int = SyncFolderService.defaultOutboxByteBudget
    ) throws
    -> SyncOutbox {
        var outbox = SyncOutbox()
        guard let clock = SyncJournal.clock(for: modelContainer) else { return outbox }
        let readContext = ModelContext(modelContainer)
        readContext.autosaveEnabled = false
        var descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.syncDirty == true && $0.analysisPending == false }
        )
        descriptor.fetchLimit = limit
        var budget = OutboxBudget(limit: maxBytes)
        let context = OutboxContext(clock: clock, includeSensitive: includeSensitive, syncKey: syncKey)
        for item in try readContext.fetch(descriptor) {
            let shouldContinue = try addItem(item, to: &outbox, budget: &budget, context: context)
            if !shouldContinue { break }
        }
        try markEmittedOnMainContext(budget.emittedStamps)
        try addCollections(to: &outbox)
        try addTombstones(to: &outbox)
        try saveOrRollback()
        return outbox
    }

    private struct OutboxContext {
        let clock: SyncClock
        let includeSensitive: Bool
        let syncKey: SyncKey
    }

    private struct OutboxBudget {
        let limit: Int
        var payloadBytes = 0
        var sentCount = 0
        var emittedStamps: [UUID: String] = [:]

        func canFit(_ additionalBytes: Int) -> Bool {
            sentCount == 0 || payloadBytes + additionalBytes <= limit
        }

        mutating func record(_ bytes: Int, id: UUID, stamp: String) {
            payloadBytes += bytes
            sentCount += 1
            emittedStamps[id] = stamp
        }
    }

    private func markEmittedOnMainContext(_ emittedStamps: [UUID: String]) throws {
        guard !emittedStamps.isEmpty else { return }
        let ids = Array(emittedStamps.keys)
        let items = try modelContext.fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { ids.contains($0.id) }
        ))
        for item in items {
            guard let stamp = emittedStamps[item.id] else { continue }
            if item.syncArrived == nil, item.syncOrigin == nil { item.syncArrived = false }
            item.syncEmittedClock = stamp
            item.syncWithdrawnClock = nil
        }
    }

    private func addItem(
        _ item: ClipboardItem,
        to outbox: inout SyncOutbox,
        budget: inout OutboxBudget,
        context: OutboxContext
    ) throws
    -> Bool {
        guard let stamp = item.changeClock.flatMap(SyncStamp.init(encoded:)) else { return true }
        switch SyncEligibility.verdict(for: item, includeSensitive: context.includeSensitive) {
        case .waitForJudgment:
            return true
        case .staysHere:
            var withdrew: String?
            if SyncEligibility.needsWithdrawal(item, includeSensitive: context.includeSensitive) {
                // By id alone: the text it holds now is what must stay here, so not even its hash leaves.
                let withdrawalStamp = context.clock.next()
                let body = SyncTombstoneRecord(id: item.id, kind: .item, plainHash: nil)
                try outbox.records.append(SyncRecord(
                    kind: .tombstone, sequence: 0, stamp: withdrawalStamp, metadata: SyncRecord.encode(body)
                ))
                withdrew = withdrawalStamp.encoded
            } else if let prior = item.syncWithdrawnClock.flatMap(SyncStamp.init(encoded:)) {
                // Re-emit a previously committed withdrawal across compaction or Reset Sync, keeping its age.
                let reemitted = SyncStamp(
                    wallMillis: prior.wallMillis,
                    counter: prior.counter,
                    deviceID: context.clock.deviceID
                )
                let body = SyncTombstoneRecord(id: item.id, kind: .item, plainHash: nil)
                try outbox.records.append(SyncRecord(
                    kind: .tombstone, sequence: 0, stamp: reemitted, metadata: SyncRecord.encode(body)
                ))
                withdrew = reemitted.encoded
            }
            outbox.settled.append(.init(row: .item, id: item.id, stamp: stamp.encoded, withdrew: withdrew))
            return true
        case .send:
            let estimatedBytes = max(item.byteSize, 0)
            guard budget.canFit(estimatedBytes) else { return false }
            guard let (record, external) = try itemRecord(item, stamp: stamp, syncKey: context.syncKey) else {
                outboxLogger.error(
                    "Settling unsyncable clip \(item.id, privacy: .private): payload missing or unreadable"
                )
                outbox.settled.append(.init(row: .item, id: item.id, stamp: stamp.encoded))
                return true
            }
            let actualBytes = max(estimatedBytes, record.payload.count + (external?.data.count ?? 0))
            guard budget.canFit(actualBytes) else { return false }
            // Mark "may have left" before writing so a concurrent secret mark or interrupted commit still withdraws.
            budget.record(actualBytes, id: item.id, stamp: stamp.encoded)
            outbox.records.append(record)
            if let external { outbox.blobs[external.name] = external.data }
            outbox.settled.append(.init(row: .item, id: item.id, stamp: stamp.encoded, sent: true))
            return true
        }
    }

    private func addCollections(to outbox: inout SyncOutbox) throws {
        for board in try modelContext.fetch(FetchDescriptor<Pinboard>(predicate: #Predicate { $0.syncDirty == true })) {
            guard let stamp = board.changeClock.flatMap(SyncStamp.init(encoded:)) else { continue }
            let body = SyncCollectionRecord(
                id: board.id, name: board.name, symbolName: board.symbolName, colorHex: board.colorHex,
                sortOrder: board.sortOrder, isSmart: board.isSmart, smartPredicateData: board.smartPredicateData,
                schemaVersion: board.schemaVersion, triggerBundleID: board.triggerBundleID
            )
            try outbox.records.append(SyncRecord(
                kind: .collection, sequence: 0, stamp: stamp, metadata: SyncRecord.encode(body)
            ))
            outbox.settled.append(.init(row: .collection, id: board.id, stamp: stamp.encoded))
        }
    }

    private func addTombstones(to outbox: inout SyncOutbox) throws {
        let rows = try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>(
            predicate: #Predicate { $0.syncDirty == true }
        ))
        for row in rows {
            guard let stamp = row.changeClock.flatMap(SyncStamp.init(encoded:)) else { continue }
            let body = SyncTombstoneRecord(
                id: row.id,
                kind: row.kindRaw == "collection" ? .collection : .item,
                plainHash: row.openPlainHash(encryption: encryption)
            )
            try outbox.records.append(SyncRecord(
                kind: .tombstone, sequence: 0, stamp: stamp, metadata: SyncRecord.encode(body)
            ))
            outbox.settled.append(.init(row: .tombstone, id: row.id, stamp: stamp.encoded))
        }
    }

    private func itemRecord(_ item: ClipboardItem, stamp: SyncStamp, syncKey: SyncKey) throws
    -> (SyncRecord, (name: String, data: Data)?)? {
        guard let blob = item.blob, let payload = blob.decryptedData() else { return nil }
        var meta = SyncItemRecord(
            id: item.id, plainHash: Data(SHA256.hash(data: payload)).hexString, mimeType: blob.mimeType,
            timestamp: item.timestamp
        )
        meta.sourceBundleID = item.sourceBundleID
        meta.sourceAppName = item.sourceAppName
        meta.sourceColorHex = Self.adoptedSourceColor(current: nil, arrived: item.sourceDominantColorHex)
        meta.isRemote = item.isRemote
        let metadata = item.metadata
        meta.curation.customTitle = metadata.customTitle
        meta.curation.userNote = metadata.userNote
        meta.curation.tags = metadata.tags
        meta.curation.customSymbolName = metadata.customSymbolName
        meta.curation.mark = metadata.mark
        meta.curation.collectionOrder = metadata.collectionOrder
        meta.curation.copiedAt = metadata.copiedAt
        meta.curation.collectionID = item.collectionID
        meta.curation.isPinned = item.isPinned
        meta.curation.expiresAt = item.expiresAt
        meta.curation.isNSFW = item.isNSFW
        meta.curation.sensitivity = item.syncSensitivity
        var body = Data()
        var external: (name: String, data: Data)?
        if payload.count > Self.inlinePayloadLimit {
            let name = syncKey.blobName(plainHash: meta.plainHash)
            meta.blobName = name
            external = (name, payload)
        } else {
            body = payload
        }
        let record = try SyncRecord(
            kind: .item,
            sequence: 0,
            stamp: stamp,
            metadata: SyncRecord.encode(meta),
            payload: body
        )
        return (record, external)
    }

    /// Settles what the transport wrote: a row whose stamp is still the one that was written is clean now. A row that
    /// changed again meanwhile stays dirty and goes out next time. Returns the number of rows marked clean.
    @discardableResult
    func commitOutbox(_ outbox: SyncOutbox) throws -> Int {
        var cleared = 0
        for entry in outbox.settled {
            let id = entry.id
            switch entry.row {
            case .item:
                var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
                descriptor.fetchLimit = 1
                guard let item = try modelContext.fetch(descriptor).first,
                      item.changeClock == entry.stamp else { continue }
                item.syncDirty = false
                if entry.sent {
                    item.syncEmittedClock = entry.stamp
                    item.syncWithdrawnClock = nil
                } else if let withdrew = entry.withdrew {
                    item.syncEmittedClock = nil
                    item.syncWithdrawnClock = withdrew
                }
                cleared += 1
            case .collection:
                var descriptor = FetchDescriptor<Pinboard>(predicate: #Predicate { $0.id == id })
                descriptor.fetchLimit = 1
                guard let board = try modelContext.fetch(descriptor).first,
                      board.changeClock == entry.stamp else { continue }
                board.syncDirty = false
                cleared += 1
            case .tombstone:
                var descriptor = FetchDescriptor<DeletedItemTombstone>(predicate: #Predicate { $0.id == id })
                descriptor.fetchLimit = 1
                guard let row = try modelContext.fetch(descriptor).first,
                      row.changeClock == entry.stamp else { continue }
                row.syncDirty = false
                cleared += 1
            }
        }
        try saveOrRollback()
        return cleared
    }
}
