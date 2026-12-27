// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation
import SQLite3

/// Clipy stores history and snippets in an SQLite database (`sqlite.db`). Clipy 1.2.1 and earlier kept them in a Realm
/// file (`default.realm`), which the newer Clipy moves over when it first opens.
public enum ClipyLibraryReader {
    private static let bundleID = "com.clipy-app.Clipy"

    public static func candidateDatabaseURLs(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    )
    -> [URL] {
        let folder = homeDirectory.appendingPathComponent("Library/Application Support/\(bundleID)", isDirectory: true)
        return [folder.appendingPathComponent("sqlite.db"), folder.appendingPathComponent("default.realm")]
    }

    public static var defaultDatabaseURL: URL {
        let candidates = candidateDatabaseURLs()
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) } ?? candidates[0]
    }

    public static func read(databaseAt url: URL) throws -> ClipboardAppLibrary {
        typealias Reader = ClipboardAppLibraryReader
        guard url.pathExtension.lowercased() != "realm" else { throw Reader.ReadError.needsUpdate }
        return try Reader.withCopy(of: url, named: "sqlite.db") { db in
            let tables = Reader.tableNames(in: db)
            guard tables.contains("pasteboardHistories"), tables.contains("pasteboardHistoryAssets") else {
                throw Reader.ReadError.notRecognized
            }
            var snippets = ClipboardAppRecords()
            if tables.contains("snippets"), tables.contains("snippetFolders") {
                try readSnippets(in: db, into: &snippets)
            }
            var history = snippets.withRoomLeft()
            try readHistory(in: db, into: &history)
            let (first, second) = (history.libraryOldestFirst, snippets.library)
            var leftOut = first.leftOut
            leftOut.add(second.leftOut)
            return ClipboardAppLibrary(records: first.records + second.records, leftOut: leftOut)
        }
    }

    private static func readHistory(in db: OpaquePointer, into found: inout ClipboardAppRecords) throws {
        typealias Reader = ClipboardAppLibraryReader
        let assetCols = Reader.columnNames(of: "pasteboardHistoryAssets", in: db)
        let rows = try Reader.prepare(db, """
        SELECT h.id, h.updateAt, a.pasteboardType, a.data
        FROM pasteboardHistories h LEFT JOIN pasteboardHistoryAssets a ON a.pasteboardHistoryID = h.id
        ORDER BY h.updateAt DESC, h.id\(assetCols.contains("index") ? ", a.\"index\"" : "")
        """)
        defer { sqlite3_finalize(rows) }
        try Reader.collectPieces(from: rows, into: &found) { rows in
            ClipboardAppItem(
                timestamp: Reader.date(from: Double(sqlite3_column_int64(rows, 1))), sourceBundleID: bundleID
            )
        } piece: { rows in
            guard let type = Reader.text(rows, 2) else { return .leftOut(.unreadable) }
            return ClipboardAppContent(uti: type, Reader.payload(rows, 3, unwrapsInlineMarker: false))
        } completing: { _, pieces in
            // The title is the start of the text, and the thumbnail a small copy of the picture: neither is the clip.
            let isEmpty = pieces.allSatisfy { if case .leftOut(.unreadable) = $0 { true } else { false } }
            return isEmpty ? [.leftOut(.missingFile)] : pieces
        }
    }

    private static func readSnippets(in db: OpaquePointer, into found: inout ClipboardAppRecords) throws {
        typealias Reader = ClipboardAppLibraryReader
        let sCols = Reader.columnNames(of: "snippets", in: db)
        let fCols = Reader.columnNames(of: "snippetFolders", in: db)
        guard sCols.contains("content"), sCols.contains("folderID"), fCols.contains("id") else { return }
        let sEnabled = sCols.contains("isEnabled") ? "COALESCE(s.isEnabled, 1) != 0" : "1 = 1"
        let fEnabled = fCols.contains("isEnabled") ? "COALESCE(f.isEnabled, 1) != 0" : "1 = 1"
        let sTitleExpr = sCols.contains("title") ? "s.title" : "NULL"
        let fTitleExpr = fCols.contains("title") ? "f.title" : "NULL"
        let orderClause = (fCols.contains("index") && sCols.contains("index"))
            ? "ORDER BY f.\"index\", f.id, s.\"index\", s.id"
            : ""
        let rows = try Reader.prepare(db, """
        SELECT \(sTitleExpr), s.content, \(fTitleExpr)
        FROM snippets s LEFT JOIN snippetFolders f ON f.id = s.folderID
        WHERE \(sEnabled) AND \(fEnabled)
        \(orderClause)
        """)
        defer { sqlite3_finalize(rows) }

        try Reader.collect(from: rows, into: &found) { rows in
            ClipboardAppItem(
                pinboard: Reader.name(rows, 2) ?? "Snippets in Clipy",
                title: Reader.title(rows, 0),
                timestamp: .now, sourceBundleID: bundleID
            )
        } contents: { rows in
            guard sqlite3_column_bytes(rows, 1) <= Reader.maxValueBytes else { return [.leftOut(.tooLarge)] }
            return [.text(Reader.text(rows, 1) ?? "")]
        }
    }
}
#endif
