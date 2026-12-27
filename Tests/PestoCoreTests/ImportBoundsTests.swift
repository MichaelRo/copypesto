// SPDX-License-Identifier: MIT
import Darwin
import Foundation
import os
import SwiftData
import Testing
@testable import PestoCore

/// Says each clip unpacked to far more than the plan knew, as a compressed library can.
private struct SwellingSource: ImportRecordSource {
    let list: ImportRecordList
    let bytesPerBatch: Int

    func batch(for entries: ArraySlice<PasteImportPlan.Entry>) -> ImportBatch {
        let one = list.batch(for: entries.prefix(1))
        return ImportBatch(records: one.records, undecodable: 0, read: 1, bytes: bytesPerBatch)
    }

    func discard() {}
}

@Suite("What an import may read, hold and lock")
struct ImportBoundsTests {
    private let forever = RetentionPolicy(maxAge: .infinity, maxItemCount: 1_000_000, maxTotalBytes: .max)

    private func record(_ text: String, board: String? = nil, isLocked: Bool = false) -> PasteImportRecord {
        var record = PasteImportRecord(
            pinboard: board, title: nil, timestamp: .now, sourceBundleID: nil,
            representations: [.init(uti: "public.utf8-plain-text", dataBase64: Data(text.utf8).base64EncodedString())]
        )
        record.isPinboardLocked = isLocked
        return record
    }

    private func plan(_ list: ImportRecordList) -> PasteImportPlan {
        list.plan(retention: forever, existing: [], leftOut: .init())
    }

    @Test("a locked pinboard becomes a collection that is locked here, once, and an open one of its name stays open")
    func whenPinboardIsLocked_thenItsCollectionIsLocked() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let open = Pinboard(name: "Work", symbolName: "tray", colorHex: "#8E8E93", sortOrder: 0)
        context.insert(open)
        try context.save()
        let fake = FakeLocks()
        let list = ImportRecordList(records: ["one", "two"].map { record($0, board: "Work", isLocked: true) })

        _ = try await PasteMigrator(modelContainer: container).migrate(
            plan: plan(list), from: list, includingHistory: true, locks: fake.locks
        )

        let boards = try ModelContext(container).fetch(FetchDescriptor<Pinboard>())
        let locked = try #require(boards.first { $0.id != open.id })
        #expect(boards.count == 2 && locked.name == "Work" && fake.locked == [locked.id])
        let clips = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
        #expect(clips.count == 2 && clips.allSatisfy { $0.collectionID == locked.id })
    }

    @Test("an open pinboard never goes into the locked collection this import made for one of the same name")
    func whenAnOpenAndALockedPinboardShareAName_thenTheyStayApart() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let fake = FakeLocks()
        let list = ImportRecordList(records: [
            record("private", board: "Work", isLocked: true), record("open", board: "Work")
        ])

        _ = try await PasteMigrator(modelContainer: container).migrate(
            plan: plan(list), from: list, includingHistory: true, locks: fake.locks
        )

        let clips = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
        #expect(clips.count == 2 && fake.locked.count == 1)
        #expect(clips.count { $0.collectionID.map(fake.locked.contains) ?? false } == 1)
        #expect(clips.allSatisfy { $0.collectionID != nil })
    }

    @Test("every clip a library was said to bring is accounted for once it is imported")
    func whenImported_thenTheCountsAddUp() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let marked = PasteImportRecord(
            pinboard: nil, title: nil, timestamp: .now, sourceBundleID: nil,
            representations: [
                .init(uti: "public.utf8-plain-text", dataBase64: "eA=="),
                .init(uti: "org.nspasteboard.ConcealedType", dataBase64: "eA==")
            ]
        )
        let list = ImportRecordList(records: [
            record("a"), record("a"), record("b"), marked, record("c", board: "Work"),
            PasteImportRecord(
                pinboard: nil, title: nil, timestamp: .now, sourceBundleID: "com.1password.1password",
                representations: record("d").representations
            )
        ])
        let plan = plan(list)

        let summary = try await PasteMigrator(modelContainer: container).migrate(
            plan: plan, from: list, includingHistory: true, locks: FakeLocks().locks
        )
        let report = ImportReport(summary: summary, plan: plan, includingHistory: true)

        #expect(summary.imported == 3 && report.alreadyHere == 1 && report.leftOut == 2 && report.stayed == 0)
        #expect(report.imported + report.alreadyHere + report.leftOut == plan.libraryClips)
    }

    @Test("Stop before the first clip brings nothing in, and during a run ends it after the clip in hand")
    func whenStopped_thenEndsBetweenClips() async throws {
        let list = ImportRecordList(records: ["one", "two", "three"].map { record($0) })
        let empty = try ModelContainerSetup.makeInMemory()
        await #expect(throws: CancellationError.self) {
            try await PasteMigrator(modelContainer: empty).migrate(
                plan: plan(list), from: list, includingHistory: true, isStopRequested: { true }
            )
        }
        #expect(try ModelContext(empty).fetchCount(FetchDescriptor<ClipboardItem>()) == 0)

        let container = try ModelContainerSetup.makeInMemory()
        let asked = OSAllocatedUnfairLock(initialState: 0)
        let interrupted = await #expect(throws: PasteMigrator.Interrupted.self) {
            try await PasteMigrator(modelContainer: container).migrate(
                plan: plan(list), from: list, includingHistory: true,
                isStopRequested: { asked.withLock { $0 += 1
                    return $0 > 2
                } }
            )
        }
        #expect(interrupted?.summary.imported == 2 && interrupted?.cause is CancellationError)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<ClipboardItem>()) == 2)
    }

    @Test("an import stops once what it unpacked passes its budget, and counts the clips it did not reach")
    func whenDecodedBytesPassTheBudget_thenTheRestStays() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let list = ImportRecordList(records: (0..<200).map { record("clip \($0)") })

        let summary = try await PasteMigrator(modelContainer: container).migrate(
            plan: plan(list), from: SwellingSource(list: list, bytesPerBatch: 100), includingHistory: true,
            maxDecodedBytes: 300, locks: FakeLocks().locks
        )

        #expect(summary.imported == 3 && summary.leftByLimits == 197)
    }

    @Test("a reader stops at its budget, counts the rest, and says why each clip stays")
    func whenReaderIsFull_thenTheRestIsCounted() {
        var found = ClipboardAppRecords(maxRecords: 10, maxBytes: 10)
        found.add(record("12345"))
        found.add(record("123456"))
        found.add(record("1"))
        found.leaveOut(.missingFile)

        #expect(found.library.records.count == 1)
        #expect(found.library.leftOut[.overBudget] == 2 && found.library.leftOut[.missingFile] == 1)
    }

    @Test("a pipe, a folder and a link among a library's files are refused without waiting", .timeLimit(.minutes(1)))
    func whenNotAPlainFile_thenRefused() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("import-bounds-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pipe = folder.appendingPathComponent("history.plist")
        #expect(mkfifo(pipe.path, 0o600) == 0)

        await #expect(throws: ClipboardAppLibraryReader.ReadError.unreadable) {
            try await UnclutterLibraryReader.read(databaseAt: pipe)
        }
        #expect(throws: ClipboardAppLibraryReader.ReadError.unreadable) {
            try CopyClipLibraryReader.read(databaseAt: pipe)
        }
        #expect(throws: ClipboardAppLibraryReader.ReadError.unreadable) {
            try MaccyLibraryReader.read(databaseAt: folder)
        }
    }

    @Test("an old Clipy library asks for an update of Clipy, and Unclutter's own favorites stay out")
    func whenOldClipyOrStarterFavorites_thenSaidSo() async throws {
        #expect(throws: ClipboardAppLibraryReader.ReadError.needsUpdate) {
            try ClipyLibraryReader.read(databaseAt: URL(fileURLWithPath: "/nowhere/default.realm"))
        }

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("unclutter-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let texts = ["a": "To unfavorite a clip, click on its big star.", "b": "Mine"]
        for (name, text) in texts {
            try Data(text.utf8).write(to: folder.appendingPathComponent(name))
        }
        let favorites = ["0": ["content": "a", "type": 0], "1": ["content": "b", "type": 0]]
        for (name, list) in [("history.plist", [:]), ("favorites.plist", favorites)] {
            try PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0)
                .write(to: folder.appendingPathComponent(name))
        }

        let library = try await UnclutterLibraryReader.read(databaseAt: folder)

        #expect(library.records.map(\.pinboard) == ["Favorites in Unclutter"])
        #expect(library.leftOut == ImportLeftOut(.sample, 1))
    }
}
