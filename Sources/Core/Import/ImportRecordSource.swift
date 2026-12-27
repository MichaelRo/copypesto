// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation

/// The clips an import read for one group of a plan. `read` can be less than the group: a source stops once what it
/// decoded passes the group's budget, and the importer asks again for the rest.
public struct ImportBatch: Sendable {
    public let records: [PasteImportRecord]
    public let undecodable: Int
    public let read: Int
    public let bytes: Int

    public init(records: [PasteImportRecord], undecodable: Int, read: Int, bytes: Int) {
        self.records = records
        self.undecodable = undecodable
        self.read = read
        self.bytes = bytes
    }
}

/// Where a planned import reads its clips from: a copy of a library read in pieces (Paste), or a library whose reader
/// already holds them (every other app).
public protocol ImportRecordSource: Sendable {
    func batch(for entries: ArraySlice<PasteImportPlan.Entry>) async throws -> ImportBatch
    func discard() async
}

/// The records of a library that was read whole. An entry's `snippetKey` is its record's place in the list.
struct ImportRecordList: ImportRecordSource {
    let records: [PasteImportRecord]

    func batch(for entries: ArraySlice<PasteImportPlan.Entry>) -> ImportBatch {
        let found = entries.compactMap { entry in
            records.indices.contains(Int(entry.snippetKey)) ? records[Int(entry.snippetKey)] : nil
        }
        return ImportBatch(
            records: found, undecodable: entries.count - found.count, read: entries.count,
            bytes: entries.reduce(0) { $0 + $1.bytes }
        )
    }

    func discard() {}

    /// Which of the records come in, by the same rules as a Paste library: pinned ones first, then history from the
    /// newest, as far as the cap and the retention setting leave room (ADR 0011).
    func plan(
        cap: ImportCap = .perImport, retention: RetentionPolicy, existing: [ExistingClip], leftOut: ImportLeftOut,
        now: Date = .now
    )
    -> PasteImportPlan {
        // The reader has held each piece to its limit already, and a clip kept in two picture formats is not too large.
        var planner = PasteImportPlanner(cap: cap, maxRecordBytes: .max)
        for (index, record) in records.enumerated() where record.pinboard != nil {
            planner.addPinboard(Self.row(index, record))
        }
        let history = records.enumerated().filter { $0.element.pinboard == nil }
            .sorted { $0.element.timestamp > $1.element.timestamp }
        for (index, record) in history {
            planner.addHistory(Self.row(index, record))
        }
        planner.addLeftOut(leftOut)
        return planner.plan(retention: retention, existing: existing, now: now)
    }

    private static func row(_ index: Int, _ record: PasteImportRecord) -> PasteImportPlanner.Row {
        PasteImportPlanner.Row(
            snippetKey: Int64(index), dataKey: Int64(index), bytes: record.payloadBytes, timestamp: record.timestamp,
            pinboard: record.pinboard, pinboardIsLocked: record.isPinboardLocked
        )
    }
}
#endif
