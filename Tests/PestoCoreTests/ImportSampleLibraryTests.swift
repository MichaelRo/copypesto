// SPDX-License-Identifier: MIT
import Foundation
import SQLite3
import Testing
@testable import PestoCore

@Suite("Libraries written by real copies of other apps")
struct ImportSampleLibraryTests {
    private static let samples = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("Fixtures/ImportSamples", isDirectory: true)

    private func text(_ record: PasteImportRecord, _ uti: String = "public.utf8-plain-text") -> String? {
        record.representations.first { $0.uti == uti }
            .flatMap { Data(base64Encoded: $0.dataBase64) }
            .flatMap { String(data: $0, encoding: .utf8) }
    }

    private func isWholePicture(_ record: PasteImportRecord) -> Bool {
        let picture = record.representations.first { $0.uti == "public.png" }
            .flatMap { Data(base64Encoded: $0.dataBase64) }
        return (picture?.count ?? 0) > 10_000 && picture?.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true
    }

    /// The eight clips copied into every app: words, Hebrew, a link, a picture, a file, a long text, lines and the
    /// last.
    private func expectWholeSet(
        _ records: [PasteImportRecord], tag: String, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let texts = records.compactMap { text($0) }
        let missing = [
            "\(tag) plain basil", "\(tag) שלום לכולם, הפגישה ב-17:30", "\(tag) lines\none\ntwo\n\nfour 🌿",
            "\(tag) last pin me"
        ].filter { !texts.contains($0) }
        #expect(missing.isEmpty, sourceLocation: sourceLocation)
        let hasLongText = texts.contains { $0.hasPrefix("\(tag) long pesto") && $0.utf8.count > 15_000 }
        #expect(hasLongText, sourceLocation: sourceLocation)
        #expect(records.contains(where: isWholePicture), sourceLocation: sourceLocation)
        let file = "file:///Users/admin/Desktop/\(tag)%20list.txt"
        #expect(records.contains { text($0, "public.file-url") == file }, sourceLocation: sourceLocation)
    }

    @Test("Paste 7: the history in full, the pinboard with its clip, and the app's own tip left out")
    func whenPaste7_thenEverythingButTheTipIsRead() async throws {
        let read = try await readEverything(Self.samples.appendingPathComponent("paste-7.2.1/db.sqlite"))

        #expect(read.plan.history.count == 15 && read.plan.pinboards.count == 1 && read.undecodable == 0)
        #expect(read.plan.leftOut == ImportLeftOut(.sample, 1) && read.plan.libraryClips == 17)
        let pinned = try #require(read.records.first)
        #expect(pinned.pinboard == "Recipes" && pinned.title == "Basil" && text(pinned) == "QA1 plain basil")
        #expect(pinned.sourceBundleID == "com.fiplab.copyclip2")
        expectWholeSet(read.records, tag: "QA3")
    }

    @Test("Paste 7: a pinboard locked in Paste says so on each of its clips, and no history clip does")
    func whenPaste7PinboardIsLocked_thenItsClipsSaySo() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("paste7-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = folder.appendingPathComponent("db.sqlite")
        try FileManager.default.copyItem(at: Self.samples.appendingPathComponent("paste-7.2.1/db.sqlite"), to: copy)
        var db: OpaquePointer?
        #expect(sqlite3_open(copy.path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, "UPDATE ZLISTENTITY SET ZRAWISLOCKED = 1 WHERE ZRAWTYPE = 2", nil, nil, nil) ==
            SQLITE_OK)
        sqlite3_close(db)

        let read = try await readEverything(copy)

        #expect(read.records.filter(\.isPinboardLocked).map(\.pinboard) == ["Recipes"])
    }

    @Test("Paste 4 and older: each of its six layouts gives the history and the pinboard", arguments: 1...6)
    func whenOlderPaste_thenEveryLayoutIsRead(version: Int) async throws {
        let read = try await readEverything(Self.samples.appendingPathComponent("paste-4/v\(version).sqlite"))

        #expect(read.records.count == 4 && read.undecodable == 0 && read.plan.leftOut.total == 0)
        #expect(read.plan.pinboards.map(\.pinboard) == ["Recipes", "Recipes"])
        #expect(Set(read.records.compactMap(\.title)) == ["t1", "t2", "t3", "t4"])
        #expect(read.records.compactMap { text($0) }.contains("old שלום לכולם"))
    }

    @Test("CleanClip 2.4: whole texts and pictures from its folder, never the preview in the database")
    func whenCleanClip_thenWholeContentsAreRead() throws {
        let url = Self.samples.appendingPathComponent("cleanclip-2.4.7/CleanClip/Storage.sqlite")
        let library = try CleanClipLibraryReader.read(databaseAt: url)

        #expect(library.records.count == 8 && library.leftOut.total == 0)
        #expect(library.records.allSatisfy { $0.pinboard == nil })
        expectWholeSet(library.records, tag: "QA6")
    }

    @Test("CopyClip 2: the text of every clip, with the app it came from")
    func whenCopyClip_thenEveryClipIsRead() throws {
        let library = try CopyClipLibraryReader.read(
            databaseAt: Self.samples.appendingPathComponent("copyclip2-3.994.6/copyclip.sqlite")
        )

        #expect(library.records.count == 14 && library.leftOut.total == 0)
        #expect(library.records.allSatisfy { $0.sourceBundleID == "com.onmyway133.PastePal" })
        #expect(library.records.compactMap { text($0) }.contains("QA2 bold words"))
    }

    @Test("PastePal 2: pictures come from the Images folder beside the library's own")
    func whenPastePal_thenPicturesAreFound() throws {
        let library = try PastePalLibraryReader.read(
            databaseAt: Self.samples.appendingPathComponent("pastepal-2.23.0/PastePal/PastePal2.sqlite")
        )

        #expect(library.records.count == 20 && library.leftOut.total == 0)
        #expect(library.records.count(where: isWholePicture) == 2)
        expectWholeSet(library.records, tag: "QA3")
        expectWholeSet(library.records, tag: "QA6")
    }

    @Test("Pastebot 3: the history of its Documents folder")
    func whenPastebot_thenTheHistoryIsRead() throws {
        let library = try PastebotLibraryReader.read(databaseAt: Self.samples.appendingPathComponent("pastebot-3.2.1"))

        #expect(library.records.count == 8 && library.leftOut.total == 0)
        expectWholeSet(library.records, tag: "QA1")
    }

    @Test("Unclutter 2.3: texts, links, pictures and files, found although the folder has moved")
    func whenUnclutter_thenEveryKindIsRead() async throws {
        let library = try await UnclutterLibraryReader.read(
            databaseAt: Self.samples.appendingPathComponent("unclutter-2.3.0/Clipboard/history.plist")
        )

        #expect(library.records.count == 10 && library.leftOut.total == 0)
        expectWholeSet(library.records, tag: "QA3")
        #expect(library.records.compactMap { text($0) }.contains("https://example.com/qa3?a=1"))
    }

    @Test("every clip of a library comes into Pesto, and a second import brings nothing twice")
    func whenALibraryIsImported_thenNothingIsLostOrDoubled() async throws {
        let cleanClip = try CleanClipLibraryReader.read(
            databaseAt: Self.samples.appendingPathComponent("cleanclip-2.4.7/CleanClip/Storage.sqlite")
        )
        let forever = RetentionPolicy(maxAge: .infinity, maxItemCount: 1_000_000, maxTotalBytes: .max)
        let container = try ModelContainerSetup.makeInMemory()
        let migrator = PasteMigrator(modelContainer: container)
        for expected in [8, 0] {
            let preview = ImportPreview(appName: "CleanClip", library: cleanClip, retention: forever, existing: [])
            let summary = try await migrator.migrate(plan: preview.plan, from: preview.source, includingHistory: true)
            #expect(summary.imported == expected)
        }
    }
}
