// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("What an import offers before it starts")
struct ImportPreviewTests {
    private let now = Date(timeIntervalSince1970: 100 * 86_400 + 7)

    private func record(daysAgo: Double, pinboard: String? = nil, text: String = "clip") -> PasteImportRecord {
        PasteImportRecord(
            pinboard: pinboard, title: nil, timestamp: now.addingTimeInterval(-daysAgo * 86_400), sourceBundleID: nil,
            representations: [.init(
                uti: "public.utf8-plain-text", dataBase64: Data(text.utf8).base64EncodedString()
            )]
        )
    }

    private func retention(days: Int, clips: Int = 5000) -> RetentionPolicy {
        RetentionPolicy(maxAge: Double(days) * 86_400, maxItemCount: clips, maxTotalBytes: 1 << 30)
    }

    private func preview(
        _ records: [PasteImportRecord], leftOut: ImportLeftOut = .init(), keep: RetentionPolicy? = nil,
        existing: [ExistingClip] = []
    )
    -> ImportPreview {
        ImportPreview(
            appName: "Maccy", library: ClipboardAppLibrary(records: records, leftOut: leftOut),
            retention: keep ?? retention(days: 1000), existing: existing, now: now
        )
    }

    @Test("a Paste plan shows its pinboards as the pinned clips and its history as the rest, with its summary")
    func whenFromPaste_thenPinboardsArePinned() {
        func entry(_ key: Int64, _ board: String?) -> PasteImportPlan.Entry {
            .init(snippetKey: key, dataKey: key, bytes: 10, timestamp: now, pinboard: board)
        }
        let plan = PasteImportPlan(
            pinboards: [entry(1, "Commands"), entry(2, "Prompts"), entry(3, "Prompts")],
            history: [entry(4, nil), entry(5, nil)], libraryClips: 30_000, leftOut: .init(.unreadable, 2),
            pinboardsLeftByCap: 0, historyLeftByCap: 0, historyTooOld: 9993, historyOverLimit: 20_000,
            displacedExisting: 0
        )

        let preview = ImportPreview(appName: "Paste", plan: plan, source: ImportRecordList(records: []))

        #expect(preview.pinnedCount == 3 && preview.historyCount == 2 && preview.hasPins)
        #expect(plan.pinSummary == "Commands (1), Prompts (2)")
        #expect(plan.unusable == 2 && plan.historyLeftByRetention == 29_993)
        #expect(plan.selectedCount + plan.leftByLimits + plan.unusable == plan.libraryClips)
        #expect(plan.lead(includingHistory: true) == .pinboardsAndNewest(2))
        #expect(plan.lead(includingHistory: false) == .pinboards)
        #expect(plan.selectedCount(includingHistory: false) == 3)
    }

    @Test("with no pinboards the summary names the newest clips, and with pinboards cut it names the first ones")
    func whenNoPinboardsOrCut_thenLeadNamesWhatIsTaken() {
        let one = PasteImportPlan.Entry(snippetKey: 1, dataKey: 1, bytes: 10, timestamp: now, pinboard: nil)
        let board = PasteImportPlan.Entry(snippetKey: 2, dataKey: 2, bytes: 10, timestamp: now, pinboard: "A")
        let newest = PasteImportPlan(
            pinboards: [], history: [one], libraryClips: 5, leftOut: .init(), pinboardsLeftByCap: 0,
            historyLeftByCap: 4, historyTooOld: 0, historyOverLimit: 0, displacedExisting: 0
        )
        let cut = PasteImportPlan(
            pinboards: [board], history: [], libraryClips: 5, leftOut: .init(), pinboardsLeftByCap: 3,
            historyLeftByCap: 1, historyTooOld: 0, historyOverLimit: 0, displacedExisting: 0
        )

        #expect(newest.lead(includingHistory: true) == .newest(1))
        #expect(cut.lead(includingHistory: true) == .firstPinboards(1))
        #expect(cut.lead(includingHistory: false) == .firstPinboards(1))
    }

    @Test("a library read whole gives its pinned clips in their order, then its history from the newest")
    func whenFromAnotherApp_thenPinnedFirstAndHistoryNewestFirst() async throws {
        let preview = preview([
            record(daysAgo: 7, text: "older"), record(daysAgo: 6, pinboard: "Pinned in Maccy", text: "pin 1"),
            record(daysAgo: 5, text: "newer"), record(daysAgo: 8, pinboard: "Pinned in Maccy", text: "pin 2")
        ], leftOut: .init(.missingFile, 4))

        let batch = try await preview.source.batch(for: (preview.plan.pinboards + preview.plan.history)[...])

        #expect(preview.pinnedCount == 2 && preview.historyCount == 2)
        #expect(preview.plan.leftOut[.missingFile] == 4 && preview.plan.libraryClips == 8)
        #expect(preview.plan.pinSummary == "Pinned in Maccy (2)")
        #expect(batch.read == 4 && batch.undecodable == 0)
        #expect(batch.records.map { Data(base64Encoded: $0.representations[0].dataBase64) }
            == ["pin 1", "pin 2", "newer", "older"].map { Data($0.utf8) })
    }

    @Test("history past Keep clips for and past Keep at most stays out, each counted for its own reason")
    func whenRetention_thenLeftOutBeforeTheImport() {
        let records = [
            record(daysAgo: 400, pinboard: "Pinned in Maccy"), record(daysAgo: 45), record(daysAgo: 400),
            record(daysAgo: 2), record(daysAgo: 3), record(daysAgo: 4)
        ]

        let plan = preview(records, keep: retention(days: 30, clips: 2)).plan

        #expect(plan.pinboards.count == 1, "a pinned clip is never too old")
        #expect(plan.historyTooOld == 2 && plan.historyOverLimit == 1)
        #expect(plan.history.map(\.timestamp) == [2.0, 3.0].map { now.addingTimeInterval(-$0 * 86_400) })
        #expect(preview(records, keep: retention(days: 500)).plan.leftByLimits == 0)
    }

    @Test("a clip imported before is recognized, but clips of one second are all looked at when Pesto lacks some")
    func whenImportedBefore_thenAlreadyInPesto() {
        let records = [record(daysAgo: 2), record(daysAgo: 3, text: "a"), record(daysAgo: 3, text: "b")]
        func held(_ daysAgo: Double) -> ExistingClip {
            (UUID(), now.addingTimeInterval(-daysAgo * 86_400), 10)
        }

        #expect(preview(records, existing: [held(2), held(3)]).plan.alreadyInPesto == 1)
        #expect(preview(records, existing: [held(2), held(3), held(3)]).plan.alreadyInPesto == 3)
    }

    @Test("a table that gives only the day proves nothing by its time, so its clips are all looked at")
    func whenDatesAreWholeMinutes_thenNoneIsTakenAsPresent() {
        let day = Date(timeIntervalSince1970: 90 * 86_400)
        let record = PasteImportRecord(
            pinboard: nil, title: nil, timestamp: day, sourceBundleID: nil,
            representations: [.init(uti: "public.utf8-plain-text", dataBase64: "bmV3")]
        )

        let plan = preview([record], existing: [(UUID(), day, 10)]).plan

        #expect(plan.history.count == 1 && plan.alreadyInPesto == 0)
    }

    @Test("a picture kept in two formats is not too large because the two together are")
    func whenTwoRepresentations_thenTheirSumIsNotAClipsLimit() {
        let half = PasteLibraryReader.maxRecordBytes / 4 * 3
        let bytes = String(repeating: "A", count: half / 3 * 4)
        let record = PasteImportRecord(
            pinboard: nil, title: nil, timestamp: now, sourceBundleID: nil,
            representations: [.init(uti: "public.png", dataBase64: bytes), .init(uti: "public.tiff", dataBase64: bytes)]
        )

        #expect(preview([record]).plan.leftOut.total == 0)
    }

    @Test("Undo is promised only for as many clips as one Undo holds")
    func whenOverOneUndo_thenNotUndoable() {
        let limit = UndoPolicy.maxClipsPerEntry
        let history = (0..<limit).map { record(daysAgo: Double($0) / 1000, text: "\($0)") }
        let preview = preview(history + [record(daysAgo: 1, pinboard: "Pinned in Maccy")])

        #expect(!preview.isUndoable(includingHistory: true))
        #expect(preview.isUndoable(includingHistory: false))
    }

    @Test("an empty library has nothing to import, and still says what it left out")
    func whenEmpty_thenNothing() {
        let preview = preview([], leftOut: .init(.unreadable, 7))

        #expect(preview.importCount(includingHistory: true) == 0)
        #expect(preview.plan.unusable == 7 && !preview.hasPins && preview.plan.pinSummary == nil)
    }
}
