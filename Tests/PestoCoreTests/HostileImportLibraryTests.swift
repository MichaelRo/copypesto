// SPDX-License-Identifier: MIT
import Darwin
import Foundation
import os
import SQLite3
import SwiftData
import Testing
@testable import PestoCore

/// A library can be damaged, or made by someone who wants what is on the Mac or its disk full.
@Suite("Libraries that should not be trusted")
struct HostileImportLibraryTests {
    private let secret = Data("hunter2".utf8)
    private static let marker = "org.nspasteboard.ConcealedType"

    private func texts(_ library: ClipboardAppLibrary) -> [String] {
        library.records.flatMap(\.representations).compactMap { Data(base64Encoded: $0.dataBase64) }
            .compactMap { String(data: $0, encoding: .utf8) }
    }

    private func maccy(_ rows: String) throws -> LibraryFixtureDatabase {
        try LibraryFixtureDatabase("""
        CREATE TABLE ZHISTORYITEM (Z_PK INTEGER, ZAPPLICATION VARCHAR, ZLASTCOPIEDAT TIMESTAMP, ZPIN VARCHAR);
        CREATE TABLE ZHISTORYITEMCONTENT (Z_PK INTEGER, ZITEM INTEGER, ZTYPE VARCHAR, ZVALUE BLOB);
        \(rows)
        """)
    }

    private func pasteNow(_ entries: [[String: Any]]) throws -> LibraryFixtureDatabase {
        try pasteNow(plist: PropertyListSerialization.data(fromPropertyList: entries, format: .binary, options: 0))
    }

    private func pasteNow(plist: Data) throws -> LibraryFixtureDatabase {
        try LibraryFixtureDatabase("""
        CREATE TABLE ZPASTEITEM (Z_PK INTEGER PRIMARY KEY, ZTEXT VARCHAR, ZTIMESTAMP TIMESTAMP);
        CREATE TABLE ZPASTEITEMDATA (Z_PK INTEGER PRIMARY KEY, ZCOMPRESSED INTEGER, ZPASTEITEM INTEGER, ZDATA BLOB);
        INSERT INTO ZPASTEITEM VALUES (1, 'hunter2', 10);
        INSERT INTO ZPASTEITEMDATA VALUES (1, 0, 1, x'\(hex(plist))');
        """)
    }

    // MARK: Private markers

    @Test("a private marker keeps a clip out by being there, whatever it holds", arguments: ["NULL", "x''", "x'01'"])
    func whenMarkerIsEmpty_thenClipStaysOut(value: String) throws {
        let text = "x'\(hex(secret))'"
        let maccy = try maccy("""
        INSERT INTO ZHISTORYITEM VALUES (1, NULL, 1, NULL);
        INSERT INTO ZHISTORYITEMCONTENT VALUES (1, 1, 'public.utf8-plain-text', \(text));
        INSERT INTO ZHISTORYITEMCONTENT VALUES (2, 1, '\(Self.marker)', \(value));
        """)
        let clipy = try LibraryFixtureDatabase("""
        CREATE TABLE pasteboardHistories (id TEXT, title TEXT, updateAt INTEGER);
        CREATE TABLE pasteboardHistoryAssets (
            id TEXT, pasteboardHistoryID TEXT, "index" INTEGER, pasteboardType TEXT, data BLOB
        );
        INSERT INTO pasteboardHistories VALUES ('h', 'hunter2', 100);
        INSERT INTO pasteboardHistoryAssets VALUES ('a', 'h', 0, 'public.utf8-plain-text', \(text));
        INSERT INTO pasteboardHistoryAssets VALUES ('b', 'h', 1, '\(Self.marker)', \(value));
        """, named: "sqlite.db")
        let cleanClip = try LibraryFixtureDatabase("""
        CREATE TABLE ZHISTORYITEM (Z_PK INTEGER, ZLASTCOPIEDAT TIMESTAMP);
        CREATE TABLE ZHISTORYITEMCONTENT (
            Z_PK INTEGER, ZITEM INTEGER, ZPERSISTENTID VARCHAR, ZTYPE VARCHAR, ZMETADATA VARCHAR, ZVALUE BLOB
        );
        INSERT INTO ZHISTORYITEM VALUES (1, 1);
        INSERT INTO ZHISTORYITEMCONTENT VALUES (1, 1, NULL, 'public.utf8-plain-text', 'hunter2', NULL);
        INSERT INTO ZHISTORYITEMCONTENT VALUES (2, 1, NULL, '\(Self.marker)', NULL, \(value));
        """)

        for library in try [
            MaccyLibraryReader.read(databaseAt: maccy.url), ClipyLibraryReader.read(databaseAt: clipy.url),
            CleanClipLibraryReader.read(databaseAt: cleanClip.url)
        ] {
            #expect(library.records.isEmpty && library.leftOut == ImportLeftOut(.concealed, 1))
        }
    }

    @Test("PasteNow: an empty private marker keeps the clip out, and its text column too")
    func whenPasteNowMarkerIsEmpty_thenClipStaysOut() throws {
        let fixture = try pasteNow([
            ["type": "public.utf8-plain-text", "data": secret], ["type": Self.marker, "data": Data()]
        ])

        let library = try PasteNowLibraryReader.read(databaseAt: fixture.url)

        #expect(library.records.isEmpty && library.leftOut == ImportLeftOut(.concealed, 1))
    }

    @Test("Paste: a private marker listed without a value, on any part of the copy, keeps it out", arguments: [0, 1])
    func whenPasteMarkerHasNoValue_thenClipStaysOut(item: Int) throws {
        var items: [[String: Any]] = (0...1).map { _ in
            ["types": ["public.utf8-plain-text"], "dataByType": ["public.utf8-plain-text": secret]]
        }
        #expect(try decoded(items) != nil)
        items[item]["types"] = ["public.utf8-plain-text", Self.marker]

        #expect(try decoded(items) == nil)
    }

    private func decoded(_ items: [[String: Any]], limit: Int = 1_000_000) throws -> [String]? {
        try PasteItemsDecoder.representations(
            in: PropertyListSerialization.data(fromPropertyList: items, format: .binary, options: 0), limit: limit
        )?.map(\.uti)
    }

    // MARK: Small files that unpack to a lot

    @Test("the same bytes named many times over count each time they are named")
    func whenBytesAreNamedAgainAndAgain_thenTheLimitHolds() throws {
        let types = (0..<100).map { "com.example.type\($0)" }
        let megabyte = Data(count: 1_000_000)
        let many: [String: Any] = ["types": types, "dataByType": Dictionary(uniqueKeysWithValues: types.map {
            ($0, megabyte)
        })]
        #expect(try decoded([many], limit: 5_000_000)?.count == 5)
        let small: [String: Any] = ["types": ["com.example"], "dataByType": ["com.example": Data([1])]]
        #expect(try decoded(Array(repeating: small, count: 1000)) != nil)
        #expect(try decoded(Array(repeating: small, count: 1001)) == nil)

        let fixture = try pasteNow(plist: binaryPlist(naming: megabyte, as: types))
        let record = try #require(PasteNowLibraryReader.read(databaseAt: fixture.url).records.first)
        #expect(record.representations.count { $0.uti.hasPrefix("com.example") } == 50)

        let crowded = try pasteNow(plist: binaryPlist(naming: Data([1]), as: ["com.example"], times: 1001))
        #expect(try PasteNowLibraryReader.read(databaseAt: crowded.url).records.first?.representations.map(\.uti)
            == ["public.utf8-plain-text"])
    }

    /// `[["type": types[0], "data": bytes], …]`, the whole list `times` over, with every entry pointing at the same
    /// bytes:
    /// a file Foundation never writes.
    private func binaryPlist(naming bytes: Data, as types: [String], times: Int = 1) -> Data {
        var plist = Data("bplist00".utf8)
        var offsets = Data()
        func bigEndian(_ value: Int, bytes: Int) -> [UInt8] {
            (0..<bytes).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
        }
        func add(_ marker: [UInt8], _ content: Data) {
            offsets.append(contentsOf: bigEndian(plist.count, bytes: 4))
            plist.append(contentsOf: marker)
            plist.append(content)
        }
        let entries = (0..<types.count).map { UInt8(4 + 2 * $0) }
        let list = Data(repeatElement(entries, count: times).joined())
        add([0xAF, 0x12] + bigEndian(list.count, bytes: 4), list)
        add([0x54], Data("type".utf8))
        add([0x54], Data("data".utf8))
        add([0x4F, 0x12] + bigEndian(bytes.count, bytes: 4), bytes)
        for (entry, type) in zip(entries, types) {
            add([0xD2], Data([1, 2, entry + 1, 3]))
            add([0x5F, 0x10, UInt8(type.utf8.count)], Data(type.utf8))
        }
        let table = plist.count
        plist.append(offsets)
        plist.append(contentsOf: [0, 0, 0, 0, 0, 0, 4, 1])
        for value in [4 + 2 * types.count, 0, table] {
            plist.append(contentsOf: bigEndian(value, bytes: 8))
        }
        return plist
    }

    @Test("a name is cut to what a name may be, and loses characters that hide or turn text")
    func whenNameIsHugeOrTricky_thenCutAndCleaned() throws {
        let fixture = try LibraryFixtureDatabase("""
        CREATE TABLE snippets (x);
        CREATE TABLE ZCDCLIPBOARDITEM (
            Z_PK INTEGER, ZSTRING VARCHAR, ZCREATEDAT TIMESTAMP, ZNAME VARCHAR, ZCOLLECTIONID VARCHAR
        );
        CREATE TABLE ZCDCOLLECTION (Z_PK INTEGER, ZID VARCHAR, ZNAME VARCHAR);
        INSERT INTO ZCDCOLLECTION VALUES (1, 'c', 'a' || char(0x202E) || replace(hex(zeroblob(50000)), '0', 'b'));
        INSERT INTO ZCDCLIPBOARDITEM VALUES (1, 'text', 1, replace(hex(zeroblob(50000)), '0', 't'), 'c');
        """)

        let record = try #require(PastePalLibraryReader.read(databaseAt: fixture.url).records.first)

        #expect(record.pinboard == "a" + String(repeating: "b", count: 99))
        #expect(record.title?.count == 1000)
    }

    @Test("a join that would run for hours is stopped, and the import says the file cannot be read")
    func whenAJoinExplodes_thenStopped() throws {
        let fixture = try maccy("""
        WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 30000)
            INSERT INTO ZHISTORYITEM SELECT 1, NULL, i, NULL FROM n;
        WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 30000)
            INSERT INTO ZHISTORYITEMCONTENT SELECT i, 1, 'public.utf8-plain-text', x'61' FROM n;
        """)
        #expect(throws: ClipboardAppLibraryReader.ReadError.unreadable) {
            try BoundedSQLite.withDatabase(at: fixture.url, maxInstructions: 5_000_000) { db in
                let rows = try ClipboardAppLibraryReader.prepare(db, """
                SELECT i.Z_PK, c.ZVALUE FROM ZHISTORYITEM i JOIN ZHISTORYITEMCONTENT c ON c.ZITEM = i.Z_PK
                ORDER BY i.ZLASTCOPIEDAT
                """)
                defer { sqlite3_finalize(rows) }
                var found = ClipboardAppRecords()
                try ClipboardAppLibraryReader.collect(from: rows, into: &found) { _ in
                    ClipboardAppItem(timestamp: .now)
                } contents: { _ in [] }
            }
        }
    }

    // MARK: Files

    @Test("the copy of a file marked Locked is removed after the import like any other")
    func whenLibraryIsLockedInFinder_thenItsCopyIsRemoved() throws {
        let fixture = try maccy("INSERT INTO ZHISTORYITEM VALUES (1, NULL, 1, NULL);")
        #expect(chflags(fixture.url.path, UInt32(UF_IMMUTABLE)) == 0)
        defer { chflags(fixture.url.path, 0) }
        var folder: URL?

        try ClipboardAppLibraryReader.withCopy(of: fixture.url, named: "copy.sqlite") { db in
            folder = sqlite3_db_filename(db, nil).map { URL(fileURLWithPath: String(cString: $0)) }?
                .deletingLastPathComponent()
        }

        let copy = try #require(folder)
        #expect(copy.lastPathComponent.hasPrefix(PestoTempFolders.importPrefix))
        #expect(!FileManager.default.fileExists(atPath: copy.path))
    }

    @Test("a pipe where Paste keeps a clip's file is no file, and nobody waits for it", .timeLimit(.minutes(1)))
    func whenPasteFileIsAPipe_thenUnusable() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("paste-pipe-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(mkfifo(folder.appendingPathComponent("pipe").path, 0o600) == 0)

        #expect(PasteExternalPayload.size(of: "pipe", in: folder) == .unusable)
        #expect(throws: PasteLibraryReader.ReadError.unreadable) {
            try PasteLibrarySnapshot.open(databaseAt: folder.appendingPathComponent("pipe"), temporaryDirectory: folder)
        }
    }

    @Test("Unclutter: a linked folder leads nowhere", arguments: ["link/private.txt", "../private.txt"])
    func whenContentIsReachedThroughALink_thenLeftOut(content: String) async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("unclutter-link-\(UUID().uuidString)", isDirectory: true)
        let library = root.appendingPathComponent("library", isDirectory: true)
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try secret.write(to: root.appendingPathComponent("private.txt"))
        try FileManager.default.createSymbolicLink(
            at: library.appendingPathComponent("link"), withDestinationURL: root
        )
        try PropertyListSerialization.data(
            fromPropertyList: ["0": ["content": content, "type": 0]], format: .binary, options: 0
        ).write(to: library.appendingPathComponent("history.plist"))

        let read = try await UnclutterLibraryReader.read(databaseAt: library)

        #expect(read.records.isEmpty && read.leftOut == ImportLeftOut(.missingFile, 1))
    }

    // MARK: Who made the clip

    @Test("an app that is gone is still known by its name when it is on the exclusion list", arguments: [
        ("/Applications/1Password 7.app", "com.agilebits.onepassword7"),
        ("/Applications/1Password.app", "com.1password.1password"),
        ("/Applications/Bitwarden 2.app", "com.bitwarden.desktop")
    ])
    func whenAnExcludedAppIsGone_thenItsNameSaysWhoItWas(path: String, bundleID: String) throws {
        try #require(!FileManager.default.fileExists(atPath: path) || Bundle(path: path) != nil)
        #expect(SourceAppAtPath.bundleID(path) == bundleID)
        #expect(SourceAppAtPath.bundleID("/Applications/No Such Notes.app") == nil)
    }

    // MARK: Locked pinboards

    @Test("a clip of a locked pinboard is in its locked collection from the first save on")
    func whenPinboardIsLocked_thenNoSaveHasItInTheOpen() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let fake = FakeLocks()
        let open = OSAllocatedUnfairLock(initialState: 0)
        let observer = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: nil, queue: nil
        ) { note in
            guard (note.object as? ModelContext)?.container == container else { return }
            let clips = (try? ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())) ?? []
            let inTheOpen = clips.count { clip in !(clip.collectionID.map(fake.locked.contains) ?? false) }
            open.withLock { $0 += inTheOpen }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        var record = PasteImportRecord(
            pinboard: "Private", title: "Mine", timestamp: .now, sourceBundleID: nil,
            representations: [.init(uti: "public.utf8-plain-text", dataBase64: secret.base64EncodedString())]
        )
        record.isPinboardLocked = true
        let list = ImportRecordList(records: [record])

        let summary = try await PasteMigrator(modelContainer: container).migrate(
            plan: list.plan(retention: .default, existing: [], leftOut: .init()), from: list, includingHistory: true,
            locks: fake.locks
        )

        #expect(summary.imported == 1 && fake.locked.count == 1)
        #expect(open.withLock { $0 } == 0)
    }
}
