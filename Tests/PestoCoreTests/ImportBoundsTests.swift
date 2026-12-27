// SPDX-License-Identifier: MIT
import Darwin
import Foundation
import os
import SwiftData
import Testing
@testable import PestoCore

/// The locks of a device that is not this one, so a test never writes the shared setting.
private final class FakeLocks: Sendable {
    private let ids: OSAllocatedUnfairLock<Set<UUID>>

    init(_ ids: Set<UUID> = []) {
        self.ids = OSAllocatedUnfairLock(initialState: ids)
    }

    var locked: Set<UUID> {
        ids.withLock { $0 }
    }

    var locks: CollectionLocks {
        CollectionLocks(current: { self.locked }, lock: { id in self.ids.withLock { _ = $0.insert(id) } })
    }
}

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
