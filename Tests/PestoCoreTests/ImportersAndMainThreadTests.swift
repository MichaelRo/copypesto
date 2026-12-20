// SPDX-License-Identifier: MIT
import Darwin
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@objc(TestPasteArchiveItem)
private final class TestPasteArchiveItem: NSObject, NSSecureCoding {
    static var supportsSecureCoding: Bool {
        true
    }

    let types: [String]
    let data: [String: Data]

    init(types: [String], data: [String: Data]) {
        self.types = types
        self.data = data
    }

    required init?(coder _: NSCoder) {
        nil
    }

    func encode(with coder: NSCoder) {
        coder.encode(types, forKey: "types")
        coder.encode(data, forKey: "data")
    }
}

@Suite("Importers, memory bounds, and main-thread hygiene")
struct ImportersAndMainThreadTests {
    private func textRecord(_ text: String, pinboard: String? = nil) -> PasteImportRecord {
        PasteImportRecord(
            pinboard: pinboard,
            title: nil,
            timestamp: .now,
            sourceBundleID: nil,
            representations: [.init(uti: "public.utf8-plain-text", dataBase64: Data(text.utf8).base64EncodedString())]
        )
    }

    // MARK: - COR-011

    @Test("COR-011: an imported pinboard never lands inside a smart collection of the same name")
    func whenSmartCollectionHasSameName_thenImportedPinboardCreatesPlainCollection() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let smart = Pinboard(name: "Links", symbolName: "link", colorHex: "#4C8DFF", sortOrder: 0, isSmart: true)
        context.insert(smart)
        try context.save()

        let summary = try await PasteMigrator(modelContainer: container)
            .migrate(records: [textRecord("https://copypesto.net", pinboard: "Links")])
        #expect(summary.imported == 1)
        let item = try #require(ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first)
        #expect(item.collectionID != nil)
        #expect(item.collectionID != smart.id)
    }

    // MARK: - COR-012

    @Test("COR-012: re-importing an existing clip leaves its collection untouched and counts it skipped")
    func whenExistingClipReimportedUnderNewPinboard_thenSkippedAndUnmoved() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let migrator = PasteMigrator(modelContainer: container)
        let history = UndoHistory()

        let first = try await migrator.migrate(records: [textRecord("keep my folder", pinboard: "Mine")])
        #expect(first.imported == 1)
        let mineID = try #require(ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first?.collectionID)

        let second = try await migrator.migrate(
            records: [textRecord("keep my folder", pinboard: "Theirs")],
            undoHistory: history
        )
        let afterID = try #require(ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first?.collectionID)
        #expect(afterID == mineID)
        #expect(second.imported == 0)
        #expect(second.skipped == 1)
        let boards = try ModelContext(container).fetch(FetchDescriptor<Pinboard>())
        #expect(!boards.contains { $0.name == "Theirs" })
    }

    // MARK: - COR-013

    @Test("COR-013: CSV, JSON, and Flycut rows beyond maxRecords are counted in skipped")
    func whenRowsExceedMaxRecords_thenOverflowIsCountedInSkipped() throws {
        let csv = "text\n" + (0..<20_010).map { "row \($0)" }.joined(separator: "\n")
        let csvFile = try GenericFileReader.read(Data(csv.utf8), fileExtension: "csv")
        let csvLibrary = GenericFileReader.library(from: csvFile, mapping: .detected(for: csvFile))
        #expect(csvLibrary.records.count == ClipboardAppLibraryReader.maxRecords)
        #expect(csvLibrary.skipped == 10)

        let jsonArray = "[" + (0..<20_005).map { "\"item \($0)\"" }.joined(separator: ",") + "]"
        let jsonFile = try GenericFileReader.read(Data(jsonArray.utf8), fileExtension: "json")
        let jsonLibrary = GenericFileReader.library(from: jsonFile, mapping: .detected(for: jsonFile))
        #expect(jsonLibrary.records.count == ClipboardAppLibraryReader.maxRecords)
        #expect(jsonLibrary.skipped == 5)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("flycut-overflow-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let flycutURL = dir.appendingPathComponent("flycut.plist")
        let entries: [[String: Any]] = (0..<20_004).map { ["Contents": "clip \($0)", "Timestamp": 1_760_000_000.0] }
        let plist: [String: Any] = ["store": ["jcList": entries]]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0).write(to: flycutURL)
        let flycutLib = try FlycutLibraryReader.read(databaseAt: flycutURL)
        #expect(flycutLib.records.count == ClipboardAppLibraryReader.maxRecords)
        #expect(flycutLib.skipped == 4)
    }

    // MARK: - COR-014

    @Test(
        "COR-014: JSON with thousands of unique keys is refused with tooLarge instead of allocating millions of cells"
    )
    func whenJSONHasTooManyUniqueKeys_thenThrowsTooLarge() {
        let objects = (0..<2000).map { "{\"k\($0)\":\"v\"}" }.joined(separator: ",")
        let data = Data("[\(objects)]".utf8)
        #expect(throws: GenericFileReader.ReadError.tooLarge) {
            try GenericFileReader.read(data, fileExtension: "json")
        }
    }

    // MARK: - PERF-012

    @Test("PERF-012: sampleTexts reads only the first rows and library caches matched date layout")
    func whenBuildingLargeCSVPreview_thenSampleTextsIsInstantAndDatesParse() throws {
        let csv = "text,date\n" + (0..<5000).map { "row \($0),12/19/2026" }.joined(separator: "\n")
        let file = try GenericFileReader.read(Data(csv.utf8), fileExtension: "csv")
        let mapping = GenericFileMapping.detected(for: file)

        let sampleTime = ContinuousClock().measure {
            let samples = GenericFileReader.sampleTexts(from: file, mapping: mapping, limit: 3)
            #expect(samples == ["row 0", "row 1", "row 2"])
        }
        #expect(sampleTime < .milliseconds(50))

        let lib = GenericFileReader.library(from: file, mapping: mapping)
        #expect(lib.records.count == 5000)
    }

    // MARK: - COR-017

    @Test("COR-017: cancelling migrate(records:) mid-run throws Interrupted with partial summary and Undo entry")
    func whenMigrateRecordsCancelledMidRun_thenThrowsInterruptedWithUndo() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let migrator = PasteMigrator(modelContainer: container)
        let undoHistory = UndoHistory()
        let records = (0..<250).map { textRecord("clip-\($0)") }

        let task = Task {
            try await migrator.migrate(records: records, undoHistory: undoHistory)
        }
        // Let at least a few clips land, then cancel the migration task.
        for _ in 0..<200 {
            let count = (try? ModelContext(container).fetchCount(FetchDescriptor<ClipboardItem>())) ?? 0
            if count >= 2 { break }
            try? await Task.sleep(for: .milliseconds(5))
        }
        task.cancel()

        do {
            _ = try await task.value
        } catch let interrupted as PasteMigrator.Interrupted {
            #expect(interrupted.summary.imported >= 1)
            #expect(undoHistory.undoLabel != nil)
        } catch is CancellationError {
            // Cancelled before first clip landed; acceptable on very slow CI runners.
        }
    }

    // MARK: - COR-018

    @Test("COR-018: Paste archive with multiple file items preserves every file path")
    func whenPasteArchiveHasMultipleFileItems_thenAllFileURLsPreserved() throws {
        let item1 = TestPasteArchiveItem(
            types: ["public.file-url"],
            data: ["public.file-url": Data("file:///tmp/first.pdf".utf8)]
        )
        let item2 = TestPasteArchiveItem(
            types: ["public.file-url"],
            data: ["public.file-url": Data("file:///tmp/second.pdf".utf8)]
        )
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        archiver.setClassName("PasteCore.PasteboardItem", for: TestPasteArchiveItem.self)
        archiver.encode([item1, item2], forKey: NSKeyedArchiveRootObjectKey)
        archiver.finishEncoding()

        let reps = try #require(PasteArchiveDecoder.representations(inArchive: archiver.encodedData))
        let fileRep = try #require(reps.first { $0.uti == "public.file-url" })
        let decoded = try #require(Data(base64Encoded: fileRep.dataBase64)
            .flatMap { String(data: $0, encoding: .utf8) })
        let urls = FileClip.urls(from: decoded)
        #expect(urls.map(\.path) == ["/tmp/first.pdf", "/tmp/second.pdf"])
    }

    // MARK: - SEC-018

    @Test("SEC-018: snippet, generic file, and SQLite sidecar readers enforce size and regular-file bounds upfront")
    func whenSparseOversizedFileOrFIFOOrLargeWAL_thenRefusedWithoutFullRead() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sec018-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // 1. Sparse oversized snippet file (1 byte over 5 MB)
        let bigSnippets = dir.appendingPathComponent("big.json")
        FileManager.default.createFile(atPath: bigSnippets.path, contents: nil)
        let h1 = try FileHandle(forWritingTo: bigSnippets)
        try h1.truncate(atOffset: UInt64(SnippetPackReader.maxBytes + 1))
        try h1.close()
        #expect(throws: SnippetPackReader.ReadError.tooLarge) {
            try SnippetPackReader.read(contentsOf: bigSnippets)
        }

        // 2. Named pipe (FIFO) must fail immediately without hanging
        let fifo = dir.appendingPathComponent("pipe.json")
        #expect(mkfifo(fifo.path, 0o600) == 0)
        #expect(throws: SnippetPackReader.ReadError.notASnippetFile) {
            try SnippetPackReader.read(contentsOf: fifo)
        }
        #expect(throws: GenericFileReader.ReadError.notRecognized) {
            try GenericFileReader.read(contentsOf: fifo)
        }

        // 3. Small SQLite DB with sparse -wal exceeding maxDatabaseBytes
        let dbURL = dir.appendingPathComponent("small.sqlite")
        try Data("SQLite format 3\0".utf8).write(to: dbURL)
        let walURL = URL(fileURLWithPath: dbURL.path + "-wal")
        FileManager.default.createFile(atPath: walURL.path, contents: nil)
        let h2 = try FileHandle(forWritingTo: walURL)
        try h2.truncate(atOffset: UInt64(ClipboardAppLibraryReader.maxDatabaseBytes + 1))
        try h2.close()
        #expect(throws: ClipboardAppLibraryReader.ReadError.tooLarge) {
            try ClipboardAppLibraryReader.withCopy(of: dbURL, named: "small.sqlite") { _ in }
        }
    }
}
