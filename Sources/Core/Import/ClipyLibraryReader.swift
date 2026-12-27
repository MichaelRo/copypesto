// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
import Foundation
import SQLite3

/// Clipy stores history and snippets in an SQLite database (`sqlite.db`). Versions before 1.4 kept them in a Realm file
/// (`default.realm`), which the newer Clipy moves over when it first opens.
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
            try readHistory(
                in: db, hasThumbnails: tables.contains("pasteboardHistoryThumbnailAssets"), into: &history
            )
            let (first, second) = (history.libraryOldestFirst, snippets.library)
            var leftOut = first.leftOut
            leftOut.add(second.leftOut)
            return ClipboardAppLibrary(records: first.records + second.records, leftOut: leftOut)
        }
    }

    private static func readHistory(
        in db: OpaquePointer,
        hasThumbnails: Bool,
        into found: inout ClipboardAppRecords
    ) throws {
        typealias Reader = ClipboardAppLibraryReader
        let assetCols = Reader.columnNames(of: "pasteboardHistoryAssets", in: db)
        let rows = try Reader.prepare(db, """
        SELECT h.id, h.title, h.updateAt, a.pasteboardType, a.data
        FROM pasteboardHistories h LEFT JOIN pasteboardHistoryAssets a ON a.pasteboardHistoryID = h.id
        ORDER BY h.updateAt DESC, h.id\(assetCols.contains("index") ? ", a.\"index\"" : "")
        """)
        defer { sqlite3_finalize(rows) }
        var title: String?
        try Reader.collectPieces(from: rows, into: &found) { rows in
            title = Reader.text(rows, 1)
            return ClipboardAppItem(
                timestamp: Reader.date(from: Double(sqlite3_column_int64(rows, 2))), sourceBundleID: bundleID
            )
        } piece: { rows in
            guard let type = Reader.text(rows, 3) else { return .leftOut(.unreadable) }
            return ClipboardAppContent(uti: type, Reader.payload(rows, 4, unwrapsInlineMarker: false))
        } completing: { id, pieces in
            var pieces = pieces
            let hasImage = pieces.compactMap(\.representation).contains {
                PasteboardTypeDetector.clipboardType(for: NSPasteboard.PasteboardType($0.uti)) == .image
            }
            if hasThumbnails, !hasImage, let thumbnail = thumbnail(ofHistory: id, in: db) {
                pieces.append(ClipboardAppContent(uti: "public.tiff", .data(thumbnail)))
            }
            let isEmpty = pieces.allSatisfy { if case .leftOut(.unreadable) = $0 { true } else { false } }
            return isEmpty ? [.text(title ?? "")] : pieces
        }
    }

    private static func thumbnail(ofHistory id: String, in db: OpaquePointer) -> Data? {
        typealias Reader = ClipboardAppLibraryReader
        guard let rows = try? Reader.prepare(db, """
        SELECT data FROM pasteboardHistoryThumbnailAssets WHERE pasteboardHistoryID = ?1 AND kind = 'image' LIMIT 1
        """) else { return nil }
        defer { sqlite3_finalize(rows) }
        return id.withCString { id in
            sqlite3_bind_text(rows, 1, id, -1, nil)
            guard sqlite3_step(rows) == SQLITE_ROW else { return nil }
            return Reader.blob(rows, 0, unwrapsInlineMarker: false)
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
                pinboard: Reader.text(rows, 2).flatMap { $0.isEmpty ? nil : $0 } ?? "Snippets in Clipy",
                title: Reader.text(rows, 0).flatMap { $0.isEmpty ? nil : $0 },
                timestamp: .now, sourceBundleID: bundleID
            )
        } contents: { rows in
            guard sqlite3_column_bytes(rows, 1) <= Reader.maxValueBytes else { return [.leftOut(.tooLarge)] }
            return [.text(Reader.text(rows, 1) ?? "")]
        }
    }
}
#endif
