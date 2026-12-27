// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Importing a big Paste library", .serialized)
struct PasteImportStreamingTests {
    private let forever = RetentionPolicy(maxAge: .infinity, maxItemCount: 1_000_000, maxTotalBytes: .max)

    /// The process footprint is shared with every suite running beside this one, so it is only asserted off CI, and as
    /// the lowest of up to three passes (a neighbor's allocation only adds to a pass); the
    /// bytes a group holds are counted exactly and asserted everywhere.
    private var assertsFootprint: Bool {
        ProcessInfo.processInfo.environment["CI"] == nil
    }

    private func heldBytes(_ batch: ImportBatch) -> Int {
        batch.records.reduce(0) { $0 + $1.representations.reduce(0) { $0 + $1.dataBase64.utf8.count } }
    }

    private func footprintBytes() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }

    @Test("a library over the cap imports its pinboards and the newest history, and every clip is accounted for")
    func whenOverTheCap_thenPinboardsAndNewestComeIn() async throws {
        let fixture = try PasteFixture()
        defer { fixture.close() }
        for index in 1...3 {
            try fixture.addSnippet(
                id: index, list: 2, title: "Board \(index)", blob: PasteFixture.archive("pinned \(index)"), seconds: 10
            )
        }
        for index in 10...29 {
            try fixture.addSnippet(
                id: index, list: 1, title: nil, blob: PasteFixture.archive("history \(index)"),
                seconds: Double(index) * 100
            )
        }
        try fixture.addSnippet(id: 40, list: 1, title: nil, blob: nil)
        let container = try ModelContainerSetup.makeInMemory()
        let snapshot = try PasteLibrarySnapshot.open(databaseAt: fixture.url)
        let plan = try await snapshot.plan(cap: ImportCap(maxClips: 10, maxBytes: .max), retention: forever)
        let progress = LockedCounts()

        let summary = try await PasteMigrator(modelContainer: container).migrate(
            plan: plan, from: snapshot, includingHistory: true
        ) { done, total in progress.record(done, total) }

        #expect(plan.libraryClips == 24 && plan.unusable == 1)
        #expect(summary.imported == 10 && summary.skipped == 0)
        #expect(summary.imported + summary.skipped + plan.leftByLimits + plan.unusable == plan.libraryClips)
        let stored = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
        #expect(stored.count == 10)
        #expect(stored.count(where: { $0.collectionID != nil && !$0.isPinned }) == 3)
        let previews = Set(stored.filter { $0.collectionID == nil }.map(\.displayPreviewText))
        #expect(previews == Set((23...29).map { "history \($0)" }))
        #expect(progress.last == [10, 10])
    }

    @Test("an import run twice adds nothing the second time, and the snapshot's copy is removed after each")
    func whenImportedTwice_thenNoDuplicatesAndNoLeftovers() async throws {
        let fixture = try PasteFixture()
        defer { fixture.close() }
        for index in 1...5 {
            try fixture.addSnippet(id: index, list: 1, title: nil, blob: PasteFixture.archive("clip \(index)"))
        }
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-stream-scratch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let container = try ModelContainerSetup.makeInMemory()

        var imported: [Int] = []
        for _ in 0..<2 {
            let snapshot = try PasteLibrarySnapshot.open(databaseAt: fixture.url, temporaryDirectory: scratch)
            let plan = try await snapshot.plan(retention: forever)
            let summary = try await PasteMigrator(modelContainer: container).migrate(
                plan: plan, from: snapshot, includingHistory: true
            )
            imported.append(summary.imported)
        }

        #expect(imported == [5, 0])
        #expect(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).count == 5)
        #expect(try FileManager.default.contentsOfDirectory(atPath: scratch.path).isEmpty)
    }

    @Test("leaving the history out imports only the pinboards")
    func whenHistoryIsLeftOut_thenOnlyPinboardsComeIn() async throws {
        let fixture = try PasteFixture()
        defer { fixture.close() }
        try fixture.addSnippet(id: 1, list: 2, title: nil, blob: PasteFixture.archive("pinned"))
        try fixture.addSnippet(id: 2, list: 1, title: nil, blob: PasteFixture.archive("history"))
        let container = try ModelContainerSetup.makeInMemory()
        let snapshot = try PasteLibrarySnapshot.open(databaseAt: fixture.url)
        let plan = try await snapshot.plan(retention: forever)

        let summary = try await PasteMigrator(modelContainer: container).migrate(
            plan: plan, from: snapshot, includingHistory: false
        )

        #expect(summary.imported == 1)
        #expect(plan.lead(includingHistory: false) == .pinboards)
    }

    @Test("clips are read in groups no bigger than the budget, and a clip over the budget is a group of its own")
    func whenBatched_thenNoGroupPassesTheBudget() {
        func entry(_ key: Int64, _ bytes: Int) -> PasteImportPlan.Entry {
            .init(snippetKey: key, dataKey: key, bytes: bytes, timestamp: .distantPast, pinboard: nil)
        }
        let sizes = [10, 10, 10, 50, 10, 10, 10, 10, 10]
        let plan = PasteImportPlan(
            pinboards: [], history: sizes.enumerated().map { entry(Int64($0.offset), $0.element) },
            libraryClips: sizes.count, leftOut: .init(), pinboardsLeftByCap: 0, historyLeftByCap: 0,
            historyTooOld: 0, historyOverLimit: 0, displacedExisting: 0
        )

        let groups = plan.batches(includingHistory: true, maxRecords: 4, maxBytes: 40)

        #expect(groups.map(\.count) == [3, 1, 4, 1])
        #expect(groups.flatMap { $0.map(\.snippetKey) } == Array(0..<9))
        #expect(groups.allSatisfy { $0.count <= 4 && ($0.count == 1 || $0.reduce(0) { $0 + $1.bytes } <= 40) })
    }

    @Test("a 400 MB library is read through with a small, flat memory peak")
    func whenLibraryIsLarge_thenMemoryStaysBounded() async throws {
        let fixture = try PasteFixture()
        defer { fixture.close() }
        let text = String(repeating: "pesto genovese basil ", count: 10_000)
        let blob = try PasteFixture.archive(text)
        try fixture.addMany(from: 1, count: 2000, list: 1, blob: blob) { Double($0) }
        let snapshot = try PasteLibrarySnapshot.open(databaseAt: fixture.url)
        let plan = try await snapshot.plan(retention: forever)
        var peak = Int.max
        var read = 0
        var largestGroup = 0

        for _ in 0..<5 where peak >= 250_000_000 {
            let baseline = footprintBytes()
            var passPeak = 0
            read = 0
            for group in plan.batches(includingHistory: true) {
                let batch = try await snapshot.batch(for: group[...])
                read += batch.records.count
                largestGroup = max(largestGroup, heldBytes(batch))
                passPeak = max(passPeak, footprintBytes() - baseline)
            }
            peak = min(peak, passPeak)
        }
        await snapshot.discard()

        #expect(read == 2000)
        #expect(blob.count * 2000 > 400_000_000)
        #expect(largestGroup <= 2 * PasteLibrarySnapshot.batchBytes, "a group held \(largestGroup / 1_048_576) MB")
        if assertsFootprint {
            #expect(peak < 350_000_000, "reading held \(peak / 1_048_576) MB; the library is 400 MB")
        }
    }

    @Test("a group of large clips is held at about its own size, not at several times it")
    func whenClipsAreLarge_thenAGroupStaysNearItsOwnSize() async throws {
        let fixture = try PasteFixture()
        defer { fixture.close() }
        let blob = try PasteFixture.archive(String(repeating: "pesto genovese basil ", count: 250_000))
        try fixture.addMany(from: 1, count: 40, list: 1, blob: blob) { Double($0) }
        let snapshot = try PasteLibrarySnapshot.open(databaseAt: fixture.url)
        let plan = try await snapshot.plan(retention: forever)
        var largestGroup = 0
        var groups = 0

        for group in plan.batches(includingHistory: true) {
            let batch = try await snapshot.batch(for: group[...])
            largestGroup = max(largestGroup, heldBytes(batch))
            groups += 1
        }
        await snapshot.discard()

        // The process footprint of such a group was measured once at 1.4 times the group (ADR 0011); it is not
        // asserted here because every suite running beside this one moves it.
        #expect(largestGroup <= 2 * PasteLibrarySnapshot.batchBytes)
        #expect(groups > 10, "40 clips of 5 MB should not be one group")
    }

    @Test("importing 2,000 ordinary clips through ingest in groups finishes and keeps every one")
    func whenImportingManyOrdinaryClips_thenAllAreKept() async throws {
        let fixture = try PasteFixture()
        defer { fixture.close() }
        let filler = String(repeating: "pesto genovese basil ", count: 15)
        try fixture.run("BEGIN;")
        for id in 1...2000 {
            try fixture.addSnippet(
                id: id, list: 1, title: nil, blob: PasteFixture.archive("clip \(id) " + filler), seconds: Double(id)
            )
        }
        try fixture.run("COMMIT;")
        let container = try ModelContainerSetup.makeInMemory()
        let snapshot = try PasteLibrarySnapshot.open(databaseAt: fixture.url)
        let plan = try await snapshot.plan(retention: forever)

        let summary = try await PasteMigrator(modelContainer: container).migrate(
            plan: plan, from: snapshot, includingHistory: true
        )
        #expect(summary.imported == 2000 && summary.skipped == 0)
    }

    @Test("an import that fails part way keeps what came in, can be undone, and says how many")
    func whenTheReadFailsPartWay_thenWhatCameInIsUndoableAndCounted() async throws {
        let fixture = try PasteFixture()
        defer { fixture.close() }
        let total = PasteLibrarySnapshot.batchRecords + 6
        try fixture.run("BEGIN;")
        for index in 1...total {
            try fixture.addSnippet(id: index, list: 1, title: nil, blob: PasteFixture.archive("clip \(index)"))
        }
        try fixture.run("COMMIT;")
        let container = try ModelContainerSetup.makeInMemory()
        let history = UndoHistory()
        let snapshot = try PasteLibrarySnapshot.open(databaseAt: fixture.url)
        let plan = try await snapshot.plan(retention: forever)

        do {
            _ = try await PasteMigrator(modelContainer: container).migrate(
                plan: plan, from: snapshot, includingHistory: true, undoHistory: history
            ) { done, _ in
                if done == PasteLibrarySnapshot.batchRecords { await snapshot.discard() }
            }
            Issue.record("the second group should not be readable")
        } catch let interrupted as PasteMigrator.Interrupted {
            #expect(interrupted.summary.imported == PasteLibrarySnapshot.batchRecords)
            #expect(interrupted.cause is PasteLibraryReader.ReadError)
        }
        let stored = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
        #expect(stored.count == PasteLibrarySnapshot.batchRecords)
        #expect(history.entryCount == 1, "the clips that came in are one Undo")
    }

    @Test("25,000-clip library respects 20,000 cap, external blobs, >50 MB skip, and corrupt cleanup")
    func whenTwentyFiveThousandClips_thenCapExternalAndCorruptCleanupHold() async throws {
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-25k-scratch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let corruptURL = scratch.appendingPathComponent("corrupt.db")
        try Data("not a sqlite database".utf8).write(to: corruptURL)
        #expect(throws: PasteLibraryReader.ReadError.self) {
            _ = try PasteLibrarySnapshot.open(databaseAt: corruptURL, temporaryDirectory: scratch)
        }
        #expect(try !FileManager.default.contentsOfDirectory(atPath: scratch.path)
            .contains { $0.hasPrefix("pesto-paste-") })

        let fixture = try PasteFixture()
        defer { fixture.close() }
        try fixture.addExternalSnippet(
            id: 1, list: 2, archive: Data(PasteFixture.archive("external-present").dropFirst()), seconds: 10
        )
        let vanishingFile = try fixture.addExternalSnippet(
            id: 2, list: 2, archive: Data(PasteFixture.archive("external-vanishing").dropFirst()), seconds: 20
        )
        let oversizedFile = try fixture.addExternalSnippet(id: 3, list: 1, archive: Data(), seconds: 30)
        let handle = try FileHandle(forWritingTo: oversizedFile)
        try handle.truncate(atOffset: UInt64(PasteLibraryReader.maxRecordBytes + 1))
        try handle.close()

        try fixture.addMany(from: 10, count: 25_000, list: 1, blob: PasteFixture.archive("history-item")) {
            Double($0)
        }

        let snapshot = try PasteLibrarySnapshot.open(databaseAt: fixture.url, temporaryDirectory: scratch)
        let plan = try await snapshot.plan(cap: .perImport, retention: forever)
        #expect(plan.selectedCount == ImportCap.perImport.maxClips)
        #expect(plan.leftOut[.tooLarge] == 1)
        #expect(plan.pinboards.count == 2)
        #expect(plan.historyLeftByCap == 5002)

        try FileManager.default.removeItem(at: vanishingFile)
        let firstGroup = try #require(plan.batches(includingHistory: true).first)
        let firstBatch = try await snapshot.batch(for: firstGroup[...])
        #expect(firstBatch.undecodable == 1)
        #expect(firstBatch.records.count == firstGroup.count - 1)
        await snapshot.discard()
        #expect(try !FileManager.default.contentsOfDirectory(atPath: scratch.path)
            .contains { $0.hasPrefix("pesto-paste-") })
    }

    @Test("bulk import sets isUndoable false, second import dedupes to 0, and mid-batch cancel cleans up")
    func whenBulkMigrated_thenNotUndoableDedupesAndCancelsSafely() async throws {
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-bulk-scratch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let bulkFixture = try PasteFixture()
        defer { bulkFixture.close() }
        let bulkCount = UndoPolicy.maxClipsPerEntry + 50
        try bulkFixture.run("BEGIN;")
        for id in 1...bulkCount {
            try bulkFixture.addSnippet(
                id: id, list: 1, title: nil, blob: PasteFixture.archive("bulk-\(id)"), seconds: Double(id)
            )
        }
        try bulkFixture.run("COMMIT;")

        let container = try ModelContainerSetup.makeInMemory()
        let history = UndoHistory()
        let snap1 = try PasteLibrarySnapshot.open(databaseAt: bulkFixture.url, temporaryDirectory: scratch)
        let plan1 = try await snap1.plan(cap: .perImport, retention: forever)
        let summary1 = try await PasteMigrator(modelContainer: container).migrate(
            plan: plan1, from: snap1, includingHistory: true, undoHistory: history
        )
        #expect(summary1.imported == bulkCount && !summary1.isUndoable && history.entryCount == 0)

        let existing = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).map {
            ExistingClip($0.id, $0.copiedAt, $0.byteSize)
        }
        let snap2 = try PasteLibrarySnapshot.open(databaseAt: bulkFixture.url, temporaryDirectory: scratch)
        let plan2 = try await snap2.plan(cap: .perImport, retention: forever, existing: existing)
        #expect(plan2.selectedCount == 0)
        let summary2 = try await PasteMigrator(modelContainer: container).migrate(
            plan: plan2, from: snap2, includingHistory: true, undoHistory: history
        )
        #expect(summary2.imported == 0)
        #expect(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).count == bulkCount)

        let cancelContainer = try ModelContainerSetup.makeInMemory()
        let snap3 = try PasteLibrarySnapshot.open(databaseAt: bulkFixture.url, temporaryDirectory: scratch)
        let plan3 = try await snap3.plan(cap: .perImport, retention: forever)
        let handleBox = CancelBox()
        let migrateTask = Task {
            try await PasteMigrator(modelContainer: cancelContainer).migrate(
                plan: plan3, from: snap3, includingHistory: true
            ) { done, _ in
                if done >= PasteLibrarySnapshot.batchRecords { handleBox.cancel() }
            }
        }
        handleBox.set(migrateTask)
        do {
            _ = try await migrateTask.value
            Issue.record("expected mid-batch cancellation")
        } catch let interrupted as PasteMigrator.Interrupted {
            #expect(interrupted.cause is CancellationError)
            #expect(interrupted.summary.imported == PasteLibrarySnapshot.batchRecords)
        } catch is CancellationError {}
        #expect(try !FileManager.default.contentsOfDirectory(atPath: scratch.path)
            .contains { $0.hasPrefix("pesto-paste-") })
    }
}

private final class CancelBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<PasteMigrator.Summary, any Error>?

    func set(_ task: Task<PasteMigrator.Summary, any Error>) {
        lock.withLock { self.task = task }
    }

    func cancel() {
        lock.withLock { task?.cancel() }
    }
}

final class LockedCounts: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [[Int]] = []

    func record(_ done: Int, _ total: Int) {
        lock.lock()
        values.append([done, total])
        lock.unlock()
    }

    var last: [Int]? {
        lock.lock()
        defer { lock.unlock() }
        return values.last
    }
}
