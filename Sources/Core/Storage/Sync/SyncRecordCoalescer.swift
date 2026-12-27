// SPDX-License-Identifier: MIT
import Foundation

/// Collapses superseded records for the same clip or collection across contiguous sync segments so a device catching
/// up does not replay every intermediate edit, mark, pin, or deleted clip one by one.
public enum SyncRecordCoalescer {
    private struct ItemState {
        var record: SyncRecord
        var seenCount = 1
        var earliestCopy: Date?
        var carriedSensitivity: String?
        var latestRecopy: Date?
        var latestTextEdited: SyncStamp?
        var mergedTextVersions: [String: UInt64] = [:]
        var latestNoteEdited: SyncStamp?
        var mergedNoteVersions: [String: UInt64] = [:]
    }

    public static func coalesce(_ records: [SyncRecord]) -> [SyncRecord] {
        guard records.count > 1 else { return records }
        var items: [UUID: ItemState] = [:]
        var collections: [UUID: SyncRecord] = [:]
        var passthrough: [SyncRecord] = []

        for record in records.sorted(by: { $0.stamp < $1.stamp }) {
            consume(record, items: &items, collections: &collections, passthrough: &passthrough)
        }

        var result: [SyncRecord] = items.values.map(finalizedItemRecord)
        result.reserveCapacity(items.count + collections.count + passthrough.count)
        result.append(contentsOf: collections.values)
        result.append(contentsOf: passthrough)
        return result.sorted { $0.stamp < $1.stamp }
    }

    private static func consume(
        _ record: SyncRecord,
        items: inout [UUID: ItemState],
        collections: inout [UUID: SyncRecord],
        passthrough: inout [SyncRecord]
    ) {
        switch record.kind {
        case .item:
            guard let meta = try? record.decodeMetadata(SyncItemRecord.self) else {
                return passthrough.append(record)
            }
            let copyTime = meta.curation.copiedAt ?? meta.timestamp
            let earliest = items[meta.id]?.earliestCopy.map { min($0, copyTime) } ?? copyTime
            let sensitivity = meta.curation.sensitivity ?? items[meta.id]?.carriedSensitivity
            let recopy = [meta.curation.copiedAgainAt, items[meta.id]?.latestRecopy].compactMap(\.self).max()
            let textEdited = [meta.textEditStamp(in: record.stamp), items[meta.id]?.latestTextEdited]
                .compactMap(\.self).max()
            let textVersions = SyncVersionVector.merged(
                items[meta.id]?.mergedTextVersions ?? [:],
                SyncVersionVector.sanitized(meta.textVersions)
            )
            let noteEdited = [meta.curation.noteEdited.map { min($0, record.stamp) }, items[meta.id]?.latestNoteEdited]
                .compactMap(\.self).max()
            let noteVersions = SyncVersionVector.merged(
                items[meta.id]?.mergedNoteVersions ?? [:],
                SyncVersionVector.sanitized(meta.curation.noteVersions)
            )
            let count = (items[meta.id]?.seenCount ?? 0) + 1
            items[meta.id] = ItemState(
                record: record, seenCount: count, earliestCopy: earliest, carriedSensitivity: sensitivity,
                latestRecopy: recopy, latestTextEdited: textEdited, mergedTextVersions: textVersions,
                latestNoteEdited: noteEdited, mergedNoteVersions: noteVersions
            )
        case .collection:
            guard let col = try? record.decodeMetadata(SyncCollectionRecord.self) else {
                return passthrough.append(record)
            }
            collections[col.id] = record
        case .tombstone:
            guard let tomb = try? record.decodeMetadata(SyncTombstoneRecord.self) else {
                return passthrough.append(record)
            }
            if tomb.kind == .item {
                items[tomb.id] = ItemState(record: record, earliestCopy: nil, carriedSensitivity: nil)
            } else {
                collections[tomb.id] = record
            }
        case .curation, .pasteCounts, .enroll, .rekey:
            passthrough.append(record)
        }
    }

    private static func finalizedItemRecord(_ state: ItemState) -> SyncRecord {
        var finalRecord = state.record
        guard state.seenCount > 1, finalRecord.kind == .item,
              var meta = try? finalRecord.decodeMetadata(SyncItemRecord.self) else { return finalRecord }
        var changed = false
        if let earliest = state.earliestCopy {
            let currentCopy = meta.curation.copiedAt ?? meta.timestamp
            if earliest < currentCopy {
                meta.curation.copiedAt = earliest
                changed = true
            }
        }
        if meta.curation.sensitivity == nil, let carried = state.carriedSensitivity {
            meta.curation.sensitivity = carried
            changed = true
        }
        if let recopy = state.latestRecopy, recopy != meta.curation.copiedAgainAt {
            meta.curation.copiedAgainAt = recopy
            changed = true
        }
        if let textEdited = state.latestTextEdited, meta.textEdited != textEdited {
            meta.textEdited = textEdited
            changed = true
        }
        if !state.mergedTextVersions.isEmpty, meta.textVersions != state.mergedTextVersions {
            meta.textVersions = state.mergedTextVersions
            changed = true
        }
        if let noteEdited = state.latestNoteEdited, meta.curation.noteEdited != noteEdited {
            meta.curation.noteEdited = noteEdited
            changed = true
        }
        if !state.mergedNoteVersions.isEmpty, meta.curation.noteVersions != state.mergedNoteVersions {
            meta.curation.noteVersions = state.mergedNoteVersions
            changed = true
        }
        if changed, let encoded = try? SyncRecord.encode(meta) {
            finalRecord.metadata = encoded
        }
        return finalRecord
    }
}
