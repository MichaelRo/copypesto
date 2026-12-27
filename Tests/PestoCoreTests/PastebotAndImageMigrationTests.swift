// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO
import SQLite3
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import PestoCore

private final class LibraryFixtureDatabase {
    let directory: URL
    let url: URL
    private var db: OpaquePointer?

    init(_ statements: String, named name: String = "Library.sqlite") throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("library-fixture-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent(name)
        guard sqlite3_open(url.path, &db) == SQLITE_OK else { throw ClipboardAppLibraryReader.ReadError.unreadable }
        guard sqlite3_exec(db, statements, nil, nil, nil) == SQLITE_OK else {
            sqlite3_close(db)
            throw ClipboardAppLibraryReader.ReadError.unreadable
        }
        sqlite3_close(db)
    }

    func createExternalFile(subpath: String, data: Data) throws -> URL {
        let target = directory.appendingPathComponent(subpath)
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: target)
        return target
    }

    deinit { try? FileManager.default.removeItem(at: directory) }
}

private func hex(_ text: String) -> String {
    Data(text.utf8).map { String(format: "%02x", $0) }.joined()
}

private func hex(_ data: Data) -> String {
    data.map { String(format: "%02x", $0) }.joined()
}

/// Pastebot 3's `Documents` folder: a `.pastebot` folder for each pasteboard, each with a database called `sql`.
private final class PastebotDocuments {
    let folder: URL

    struct Piece {
        let item: Int
        let type: String
        let data: Data

        init(_ item: Int, _ type: String, _ data: Data) {
            (self.item, self.type, self.data) = (item, type, data)
        }
    }

    struct Clip {
        var id: String
        var title: String?
        var time: Double
        var data: [Piece]

        init(_ id: String, _ text: String, title: String? = nil, time: Double) {
            self.id = id
            self.title = title
            self.time = time
            data = [Piece(0, "public.utf8-plain-text", Data(text.utf8))]
        }
    }

    init() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("pastebot-documents-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    @discardableResult
    func add(_ file: String, name: String, order: [String] = [], _ clips: [Clip]) throws -> URL {
        let board = folder.appendingPathComponent("\(file).pastebot", isDirectory: true)
        try FileManager.default.createDirectory(at: board, withIntermediateDirectories: true)
        var rows = ""
        for clip in clips {
            let title = clip.title.map { "'\($0)'" } ?? "NULL"
            rows += "INSERT INTO entries VALUES ('\(clip.id)', \(title), 'com.apple.Notes', \(clip.time), 1);\n"
            for piece in clip.data {
                rows += "INSERT INTO types_data (entry_uuid, item_index, type, data) "
                    + "VALUES ('\(clip.id)', \(piece.item), '\(piece.type)', x'\(hex(piece.data))');\n"
            }
        }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open(board.appendingPathComponent("sql").path, &db) == SQLITE_OK, sqlite3_exec(db, """
        CREATE TABLE pasteboard (name TEXT, entry_uuids TEXT);
        CREATE TABLE entries (uuid TEXT PRIMARY KEY, title TEXT, source_bundle_identifier TEXT, copied_at REAL,
            item_count INTEGER);
        CREATE TABLE types_data (id INTEGER PRIMARY KEY, entry_uuid TEXT, item_index INTEGER, type TEXT, data BLOB);
        INSERT INTO pasteboard VALUES ('\(name)', '\(order.joined(separator: ","))');
        \(rows)
        """, nil, nil, nil) == SQLITE_OK else { throw ClipboardAppLibraryReader.ReadError.unreadable }
        return board
    }
}

private func texts(_ library: ClipboardAppLibrary) -> [String] {
    library.records.compactMap { record in
        record.representations.first.flatMap { Data(base64Encoded: $0.dataBase64) }
            .flatMap { String(data: $0, encoding: .utf8) }
    }
}

@Suite("Pastebot library reader")
struct PastebotLibraryReaderTests {
    @Test("pasteboards come first in the person's order, then the history from the newest, with titles and apps")
    func whenPasteboardsAndHistory_thenBothInOrder() throws {
        let documents = try PastebotDocuments()
        try documents.add("general", name: "Clipboard", [
            .init("h1", "older", time: 1_760_000_000), .init("h2", "newer", time: 1_760_000_100)
        ])
        try documents.add("A1", name: "Work", order: ["w2", "w1"], [
            .init("w1", "second", time: 1_760_000_000), .init("w2", "first", title: "Reply", time: 1_760_000_050)
        ])

        let library = try PastebotLibraryReader.read(databaseAt: documents.folder)

        #expect(texts(library) == ["first", "second", "newer", "older"])
        #expect(library.records.map(\.pinboard) == ["Work", "Work", nil, nil])
        #expect(library.records[0].title == "Reply" && library.records[0].sourceBundleID == "com.apple.Notes")
        #expect(library.records[2].timestamp == Date(timeIntervalSince1970: 1_760_000_100))
        #expect(library.leftOut.total == 0)
    }

    @Test("one pasteboard can be chosen by its folder or by the database in it")
    func whenOnePasteboardChosen_thenOnlyItIsRead() throws {
        let documents = try PastebotDocuments()
        try documents.add("general", name: "Clipboard", [.init("h1", "history", time: 1_760_000_000)])
        let work = try documents.add("A1", name: "Work", [.init("w1", "work", time: 1_760_000_000)])

        #expect(try texts(PastebotLibraryReader.read(databaseAt: work)) == ["work"])
        #expect(try texts(PastebotLibraryReader.read(databaseAt: work.appendingPathComponent("sql"))) == ["work"])
    }

    @Test("a pasteboard Pastebot made itself is a sample, and a filter over the others holds nothing")
    func whenStarterOrFilter_thenLeftOut() throws {
        let documents = try PastebotDocuments()
        try documents.add("S1", name: "Creative Quotes", [
            .init("s1", "quote 1", time: 1_760_000_000.001), .init("s2", "quote 2", time: 1_760_000_000.004)
        ])
        let filter = try documents.add("F1", name: "Links", [.init("f1", "a link", time: 1_760_000_000)])
        try Data().write(to: filter.appendingPathComponent("ItemValueMatches.plist"))
        try documents.add("A1", name: "Work", [.init("w1", "mine", time: 1_760_000_000)])

        let library = try PastebotLibraryReader.read(databaseAt: documents.folder)

        #expect(texts(library) == ["mine"])
        #expect(library.leftOut[.sample] == 2 && library.leftOut.total == 2)
    }

    @Test("a copy of several files is one clip of them all, and the pictures inside Pastebot itself are samples")
    func whenFiles_thenOneClip() throws {
        let documents = try PastebotDocuments()
        var files = PastebotDocuments.Clip("h1", "", time: 1_760_000_000)
        files.data = [
            .init(0, "public.file-url", Data("file:///Users/a/One.pdf".utf8)),
            .init(0, "public.utf8-plain-text", Data("One.pdf".utf8)),
            .init(1, "public.file-url", Data("file:///Users/a/Two.pdf".utf8)),
            .init(1, "public.utf8-plain-text", Data("Two.pdf".utf8))
        ]
        var sample = PastebotDocuments.Clip("h2", "", time: 1_760_000_100)
        sample.data = [
            .init(0, "public.file-url", Data("file:///Applications/Pastebot.app/Contents/Resources/a.gif".utf8))
        ]
        try documents.add("general", name: "Clipboard", [files, sample])

        let library = try PastebotLibraryReader.read(databaseAt: documents.folder)

        let record = try #require(library.records.first)
        #expect(library.records.count == 1 && library.leftOut[.sample] == 1)
        #expect(record.representations.map(\.uti) == ["public.file-url", "public.utf8-plain-text"])
        #expect(texts(library) == ["file:///Users/a/One.pdf\nfile:///Users/a/Two.pdf"])
    }

    @Test("a folder without pasteboards, another database, a linked database or a missing folder is refused")
    func whenNotPastebot_thenRefused() throws {
        typealias ReadError = ClipboardAppLibraryReader.ReadError
        let documents = try PastebotDocuments()
        #expect(throws: ReadError.notRecognized) { try PastebotLibraryReader.read(databaseAt: documents.folder) }
        #expect(throws: ReadError.notFound) {
            try PastebotLibraryReader.read(databaseAt: documents.folder.appendingPathComponent("gone"))
        }
        let other = documents.folder.appendingPathComponent("general.pastebot", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let pipe = other.appendingPathComponent("sql")
        #expect(mkfifo(pipe.path, 0o600) == 0)
        #expect(throws: ReadError.unreadable) { try PastebotLibraryReader.read(databaseAt: documents.folder) }
    }

    @Test("Pastebot's folder is the one in its own container")
    func whenDefault_thenContainer() {
        let home = URL(fileURLWithPath: "/Users/a", isDirectory: true)
        #expect(PastebotLibraryReader.documentsFolder(homeDirectory: home).path
            == "/Users/a/Library/Containers/com.tapbots.Pastebot3Mac/Data/Documents")
    }
}

@Suite("End-to-end PasteMigrator ingestion of imported images")
struct ClipboardAppImageMigrationTests {
    private func makeImage(type: UTType, green: Double) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: green, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil))
        try CGImageDestinationAddImage(destination, #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    @Test("imported images from Maccy, Alfred, CleanClip, PasteNow, PastePal, Pastebot, and Clipy ingest cleanly")
    func whenReadersImportImages_thenMigratorIngestsEncryptedImageItems() async throws {
        let png = try makeImage(type: .png, green: 0.15)
        let tiff = try makeImage(type: .tiff, green: 0.45)
        let jpeg = try makeImage(type: .jpeg, green: 0.75)

        let maccyUUID = "10000000-0000-4000-8000-000000000001"
        let maccy = try LibraryFixtureDatabase("""
        CREATE TABLE ZHISTORYITEM (Z_PK INTEGER PRIMARY KEY, ZAPPLICATION VARCHAR, ZFIRSTCOPIEDAT TIMESTAMP,
            ZLASTCOPIEDAT TIMESTAMP, ZPIN VARCHAR, ZTITLE VARCHAR);
        CREATE TABLE ZHISTORYITEMCONTENT (Z_PK INTEGER PRIMARY KEY, ZITEM INTEGER, ZTYPE VARCHAR, ZVALUE BLOB);
        INSERT INTO ZHISTORYITEM VALUES (1, 'com.apple.Preview', 700000000, 700000100, 'pin', 'img');
        INSERT INTO ZHISTORYITEMCONTENT VALUES (1, 1, 'public.png', x'\("02" + hex(maccyUUID) + "00")');
        """, named: "Storage.sqlite")
        _ = try maccy.createExternalFile(subpath: ".Storage_SUPPORT/_EXTERNAL_DATA/\(maccyUUID)", data: png)

        let alfred = try LibraryFixtureDatabase("""
        CREATE TABLE clipboard (item TEXT, ts DECIMAL(10,2), app TEXT, apppath TEXT, dataType INTEGER, dataHash TEXT);
        INSERT INTO clipboard VALUES ('Image', 1760000000, NULL, NULL, 1, 'shot.tiff');
        """, named: "clipboard.alfdb")
        _ = try alfred.createExternalFile(subpath: "clipboard.alfdb.data/shot.tiff", data: tiff)

        let cleanclip = try LibraryFixtureDatabase("""
        CREATE TABLE ZHISTORYITEM (Z_PK INTEGER PRIMARY KEY, ZAPPLICATION VARCHAR, ZFIRSTCOPIEDAT TIMESTAMP,
            ZLASTCOPIEDAT TIMESTAMP, ZALIAS VARCHAR, ZPIN VARCHAR, ZTITLE VARCHAR);
        CREATE TABLE ZHISTORYITEMCONTENT (Z_PK INTEGER PRIMARY KEY, ZITEM INTEGER, ZPERSISTENTID VARCHAR,
            ZTYPE VARCHAR, ZMETADATA VARCHAR, ZPREVIEWDATA BLOB, ZVALUE BLOB);
        INSERT INTO ZHISTORYITEM VALUES (1, NULL, 1, 2, 'Design Mock', NULL, '\u{FFFC}');
        INSERT INTO ZHISTORYITEMCONTENT VALUES (1, 1, NULL, 'public.png', NULL, x'\(hex(jpeg))', NULL);
        """)

        let records = try MaccyLibraryReader.read(databaseAt: maccy.url).records
            + AlfredLibraryReader.read(databaseAt: alfred.url).records
            + CleanClipLibraryReader.read(databaseAt: cleanclip.url).records

        let container = try ModelContainerSetup.makeInMemory()
        let summary = try await PasteMigrator(modelContainer: container).migrate(records: records)

        #expect(summary.imported == 3)
        let items = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
        #expect(items.count == 3)
        #expect(items.allSatisfy { $0.type == .image && $0.pixelWidth == 8 && $0.pixelHeight == 8 })
        #expect(items.contains { $0.collectionID != nil && !$0.isPinned && $0.customTitle == nil })
        #expect(items.contains { $0.customTitle == "Design Mock" })
    }

    @Test("imported images from PasteNow, PastePal, Pastebot, and Clipy ingest cleanly")
    func whenOtherReadersImportImages_thenMigratorIngestsEncryptedImageItems() async throws {
        let png = try makeImage(type: .png, green: 0.25)
        let tiffBot = try makeImage(type: .tiff, green: 0.55)
        let tiffClipy = try makeImage(type: .tiff, green: 0.65)
        let jpeg = try makeImage(type: .jpeg, green: 0.85)
        let plist = try PropertyListSerialization.data(
            fromPropertyList: [["type": "public.png", "data": png]], format: .binary, options: 0
        )
        let lzfse = try Data([0x01]) + ((plist as NSData).compressed(using: .lzfse) as Data)
        let pastenow = try LibraryFixtureDatabase("""
        CREATE TABLE ZPASTEITEM (Z_PK INTEGER PRIMARY KEY, ZTITLE VARCHAR, ZTEXT VARCHAR, ZTIMESTAMP TIMESTAMP,
            ZAPPBUNDLEID VARCHAR, ZBASEUNIFORMTYPE VARCHAR, ZITEMDATA INTEGER);
        CREATE TABLE ZPASTEITEMDATA (Z_PK INTEGER PRIMARY KEY, ZCOMPRESSED INTEGER, ZPASTEITEM INTEGER, ZDATA BLOB);
        INSERT INTO ZPASTEITEM VALUES (1, 'PN Shot', NULL, 10, NULL, 'public.image', 1);
        INSERT INTO ZPASTEITEMDATA VALUES (1, 1, 1, x'\(hex(lzfse))');
        """)
        let pastepal = try LibraryFixtureDatabase("""
        CREATE TABLE ZCDCLIPBOARDITEM (Z_PK INTEGER PRIMARY KEY, ZCREATEDAT TIMESTAMP,
            ZNAME VARCHAR, ZCONTENTIMAGEFILEURL VARCHAR);
        INSERT INTO ZCDCLIPBOARDITEM VALUES (1, 20, 'Pal Shot', 'shot.jpg');
        """, named: "PastePal2.sqlite")
        _ = try pastepal.createExternalFile(subpath: "shot.jpg", data: jpeg)
        let pastebot = try PastebotDocuments()
        var shot = PastebotDocuments.Clip("p1", "", title: "Bot Shot", time: 1_760_000_000)
        shot.data = [.init(0, "public.tiff", tiffBot)]
        try pastebot.add("general", name: "Clipboard", [shot])
        let clipy = try LibraryFixtureDatabase("""
        CREATE TABLE pasteboardHistories (id TEXT PRIMARY KEY NOT NULL, title TEXT,
            pasteboardTypes TEXT, deviceID TEXT, updateAt INTEGER);
        CREATE TABLE pasteboardHistoryAssets (id TEXT PRIMARY KEY NOT NULL, pasteboardHistoryID TEXT NOT NULL,
            "index" INTEGER, pasteboardType TEXT, data BLOB);
        CREATE TABLE pasteboardHistoryThumbnailAssets (pasteboardHistoryID TEXT PRIMARY KEY NOT NULL,
            kind TEXT NOT NULL, data BLOB NOT NULL);
        INSERT INTO pasteboardHistories VALUES ('h1', '', '["public.tiff"]', NULL, 40);
        INSERT INTO pasteboardHistoryThumbnailAssets VALUES ('h1', 'image', x'\(hex(tiffClipy))');
        """)
        let records = try PasteNowLibraryReader.read(databaseAt: pastenow.url).records
            + PastePalLibraryReader.read(databaseAt: pastepal.url).records
            + PastebotLibraryReader.read(databaseAt: pastebot.folder).records
            + ClipyLibraryReader.read(databaseAt: clipy.url).records

        let container = try ModelContainerSetup.makeInMemory()
        let summary = try await PasteMigrator(modelContainer: container).migrate(records: records)

        #expect(summary.imported == 4)
        let items = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
        #expect(items.count == 4)
        #expect(items.allSatisfy { $0.type == .image && $0.pixelWidth == 8 && $0.pixelHeight == 8 })
        #expect(items.contains { $0.customTitle == "PN Shot" })
        #expect(items.contains { $0.customTitle == "Pal Shot" })
        #expect(items.contains { $0.customTitle == "Bot Shot" })
    }
}
