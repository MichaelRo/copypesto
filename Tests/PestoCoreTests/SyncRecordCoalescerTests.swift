// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Sync record coalescing collapses intermediate edits across contiguous segments")
struct SyncRecordCoalescerTests {
    private func itemRecord(
        id: UUID,
        wallMillis: UInt64,
        counter: UInt32 = 0,
        timestamp: TimeInterval,
        copiedAt: TimeInterval? = nil,
        mark: ClipMark? = nil,
        isPinned: Bool = false
    ) throws
    -> SyncRecord {
        var meta = SyncItemRecord(
            id: id,
            plainHash: "hash-\(id.uuidString)",
            mimeType: "public.utf8-plain-text",
            timestamp: Date(timeIntervalSince1970: timestamp)
        )
        meta.curation.copiedAt = copiedAt.map { Date(timeIntervalSince1970: $0) }
        meta.curation.mark = mark
        meta.curation.isPinned = isPinned
        return try SyncRecord(
            kind: .item,
            sequence: 0,
            stamp: SyncStamp(wallMillis: wallMillis, counter: counter, deviceID: "mac-a"),
            metadata: SyncRecord.encode(meta),
            payload: Data("hello".utf8)
        )
    }

    private func tombstoneRecord(
        id: UUID,
        kind: SyncTombstoneRecord.Kind = .item,
        wallMillis: UInt64,
        counter: UInt32 = 0
    ) throws
    -> SyncRecord {
        try SyncRecord(
            kind: .tombstone,
            sequence: 0,
            stamp: SyncStamp(wallMillis: wallMillis, counter: counter, deviceID: "mac-a"),
            metadata: SyncRecord.encode(SyncTombstoneRecord(id: id, kind: kind, plainHash: nil))
        )
    }

    @Test("multiple edits to the same clip collapse to the latest record while keeping earliest copiedAt")
    func whenItemEditedMultipleTimes_thenCoalescesToLatestWithEarliestCopiedAt() throws {
        let id = UUID()
        let r1 = try itemRecord(id: id, wallMillis: 1000, timestamp: 100, copiedAt: 90, mark: .blue)
        let r2 = try itemRecord(id: id, wallMillis: 2000, timestamp: 200, copiedAt: nil, mark: .green, isPinned: true)
        let r3 = try itemRecord(id: id, wallMillis: 3000, timestamp: 300, copiedAt: 150, mark: .red, isPinned: true)

        let coalesced = SyncRecordCoalescer.coalesce([r3, r1, r2])
        #expect(coalesced.count == 1)
        let decoded = try coalesced[0].decodeMetadata(SyncItemRecord.self)
        #expect(coalesced[0].stamp.wallMillis == 3000)
        #expect(decoded.curation.mark == .red)
        #expect(decoded.curation.isPinned == true)
        #expect(decoded.curation.copiedAt == Date(timeIntervalSince1970: 90))
    }

    @Test("a later tombstone drops earlier item records for that id while keeping the tombstone")
    func whenItemCreatedThenDeleted_thenOnlyTombstoneRemains() throws {
        let id = UUID()
        let created = try itemRecord(id: id, wallMillis: 1000, timestamp: 100)
        let edited = try itemRecord(id: id, wallMillis: 2000, timestamp: 100, isPinned: true)
        let deleted = try tombstoneRecord(id: id, wallMillis: 3000)

        let coalesced = SyncRecordCoalescer.coalesce([created, edited, deleted])
        #expect(coalesced.count == 1)
        #expect(coalesced[0].kind == .tombstone)
        #expect(coalesced[0].stamp.wallMillis == 3000)
    }

    @Test("a re-create after a tombstone keeps the later item record")
    func whenItemDeletedThenRecreated_thenLaterItemRemains() throws {
        let id = UUID()
        let deleted = try tombstoneRecord(id: id, wallMillis: 1000)
        let recreated = try itemRecord(id: id, wallMillis: 2000, timestamp: 200)

        let coalesced = SyncRecordCoalescer.coalesce([deleted, recreated])
        #expect(coalesced.count == 1)
        #expect(coalesced[0].kind == .item)
        #expect(coalesced[0].stamp.wallMillis == 2000)
    }

    @Test("collection edits collapse to latest and distinct items stay in stamp order")
    func whenMultipleEntitiesPresent_thenEachCollapsesIndependentlyInStampOrder() throws {
        let itemA = UUID()
        let itemB = UUID()
        let colID = UUID()
        let records: [SyncRecord] = try [
            itemRecord(id: itemA, wallMillis: 1000, timestamp: 100),
            itemRecord(id: itemB, wallMillis: 1500, timestamp: 150),
            SyncRecord(
                kind: .collection, sequence: 0,
                stamp: SyncStamp(wallMillis: 2000, counter: 0, deviceID: "mac-a"),
                metadata: SyncRecord.encode(SyncCollectionRecord(
                    id: colID, name: "Old", symbolName: "tray", colorHex: "#000000",
                    sortOrder: 0, isSmart: false, smartPredicateData: nil, schemaVersion: 1, triggerBundleID: nil
                ))
            ),
            itemRecord(id: itemA, wallMillis: 2500, timestamp: 250, mark: .purple),
            SyncRecord(
                kind: .collection, sequence: 0,
                stamp: SyncStamp(wallMillis: 3000, counter: 0, deviceID: "mac-a"),
                metadata: SyncRecord.encode(SyncCollectionRecord(
                    id: colID, name: "New", symbolName: "tray", colorHex: "#000000",
                    sortOrder: 0, isSmart: false, smartPredicateData: nil, schemaVersion: 1, triggerBundleID: nil
                ))
            )
        ]

        let coalesced = SyncRecordCoalescer.coalesce(records)
        #expect(coalesced.count == 3)
        #expect(coalesced.map(\.stamp.wallMillis) == [1500, 2500, 3000])
        let col = try coalesced[2].decodeMetadata(SyncCollectionRecord.self)
        #expect(col.name == "New")
    }

    @Test("coalescing preserves carried sensitivity when a later record omits it")
    func whenEarlierRecordHasSensitivityAndLaterOmitsIt_thenSensitivityIsPreserved() throws {
        let id = UUID()
        var firstMeta = SyncItemRecord(
            id: id, plainHash: "h", mimeType: "public.utf8-plain-text",
            timestamp: Date(timeIntervalSince1970: 100)
        )
        firstMeta.curation.sensitivity = SensitivityCategory.markedSecret.rawValue
        let r1 = try SyncRecord(
            kind: .item, sequence: 0,
            stamp: SyncStamp(wallMillis: 1000, counter: 0, deviceID: "mac-a"),
            metadata: SyncRecord.encode(firstMeta), payload: Data("secret".utf8)
        )
        let r2 = try itemRecord(id: id, wallMillis: 2000, timestamp: 100, mark: .blue)

        let coalesced = SyncRecordCoalescer.coalesce([r1, r2])
        #expect(coalesced.count == 1)
        let decoded = try coalesced[0].decodeMetadata(SyncItemRecord.self)
        #expect(decoded.curation.sensitivity == SensitivityCategory.markedSecret.rawValue)
        #expect(decoded.curation.mark == .blue)
    }

    @Test("A re-copy survives a later record from a device that does not know the field")
    func whenEarlierRecordHasARecopyAndLaterOmitsIt_thenTheRecopyIsPreserved() throws {
        let id = UUID()
        let recopied = Date(timeIntervalSince1970: 500)
        var first = try itemRecord(id: id, wallMillis: 100, timestamp: 100)
        var meta = try first.decodeMetadata(SyncItemRecord.self)
        meta.curation.copiedAgainAt = recopied
        first.metadata = try SyncRecord.encode(meta)

        let later = try itemRecord(id: id, wallMillis: 200, timestamp: 100)

        let result = try #require(SyncRecordCoalescer.coalesce([first, later]).first)

        #expect(try result.decodeMetadata(SyncItemRecord.self).curation.copiedAgainAt == recopied)
    }
}
