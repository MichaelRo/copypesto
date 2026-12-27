// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation
import SQLite3

/// Maccy keeps its history in `Storage.sqlite` (seen in 0.27, 1.0 and 2.8):
/// `ZHISTORYITEM` (app, copy times, pin) and `ZHISTORYITEMCONTENT` (pasteboard types and `ZVALUE` blobs).
public enum MaccyLibraryReader {
    public static func candidateDatabaseURLs(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    )
    -> [URL] {
        let library = homeDirectory.appendingPathComponent("Library", isDirectory: true)
        return [
            library.appendingPathComponent(
                "Containers/org.p0deje.Maccy/Data/Library/Application Support/Maccy/Storage.sqlite"
            ),
            library.appendingPathComponent("Application Support/Maccy/Storage.sqlite"),
            library.appendingPathComponent(
                "Containers/org.p0deje.Maccy/Data/Library/Application Support/Maccy/CoreData.sqlite"
            ),
            library.appendingPathComponent("Application Support/Maccy/CoreData.sqlite")
        ]
    }

    public static var defaultDatabaseURL: URL {
        let candidates = candidateDatabaseURLs()
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) } ?? candidates[0]
    }

    public static func read(databaseAt url: URL) throws -> ClipboardAppLibrary {
        typealias Reader = ClipboardAppLibraryReader
        return try Reader.withCopy(of: url, named: url.lastPathComponent) { db, externalFolder in
            guard Reader.hasTables(db, ["ZHISTORYITEM", "ZHISTORYITEMCONTENT"]) else {
                throw Reader.ReadError.notRecognized
            }
            let query = try makeQuery(in: db)
            let rows = try Reader.prepare(db, query)
            defer { sqlite3_finalize(rows) }
            return try collectRecords(from: rows, externalFolder: externalFolder)
        }
    }

    private static func makeQuery(in db: OpaquePointer) throws -> String {
        typealias Reader = ClipboardAppLibraryReader
        let itemCols = Reader.columnNames(of: "ZHISTORYITEM", in: db)
        let contentCols = Reader.columnNames(of: "ZHISTORYITEMCONTENT", in: db)
        guard itemCols.contains("Z_PK"), contentCols.contains("ZITEM"),
              contentCols.contains("ZTYPE"), contentCols.contains("ZVALUE") else
        {
            throw Reader.ReadError.notRecognized
        }
        let appExpr = itemCols.contains("ZAPPLICATION") ? "i.ZAPPLICATION" : "NULL"
        let timeExpr = switch (itemCols.contains("ZLASTCOPIEDAT"), itemCols.contains("ZFIRSTCOPIEDAT")) {
        case (true, true): "COALESCE(i.ZLASTCOPIEDAT, i.ZFIRSTCOPIEDAT)"
        case (true, false): "i.ZLASTCOPIEDAT"
        case (false, true): "i.ZFIRSTCOPIEDAT"
        case (false, false): "0"
        }
        let orderTime = itemCols.contains("ZLASTCOPIEDAT")
            ? "i.ZLASTCOPIEDAT DESC, "
            : (itemCols.contains("ZFIRSTCOPIEDAT") ? "i.ZFIRSTCOPIEDAT DESC, " : "")
        let pinExpr = itemCols.contains("ZPIN") ? "i.ZPIN" : "NULL"
        return """
        SELECT i.Z_PK, \(appExpr), \(timeExpr), \(pinExpr), c.ZTYPE, c.ZVALUE
        FROM ZHISTORYITEM i LEFT JOIN ZHISTORYITEMCONTENT c ON c.ZITEM = i.Z_PK
        ORDER BY COALESCE(\(pinExpr), '') = '', \(orderTime)i.Z_PK DESC, c.Z_PK
        """
    }

    private static func collectRecords(
        from rows: OpaquePointer,
        externalFolder: URL
    ) throws
    -> ClipboardAppLibrary {
        typealias Reader = ClipboardAppLibraryReader
        var found = ClipboardAppRecords()
        try Reader.collectPieces(from: rows, into: &found) { rows in
            ClipboardAppItem(
                pinboard: (Reader.text(rows, 3) ?? "").isEmpty ? nil : "Pinned in Maccy",
                timestamp: Reader.date(from: sqlite3_column_double(rows, 2)),
                sourceBundleID: Reader.text(rows, 1)
            )
        } piece: { rows in
            guard let type = Reader.text(rows, 4) else { return .leftOut(.unreadable) }
            return ClipboardAppContent(uti: type, Reader.payload(rows, 5, externalFolder: externalFolder))
        }
        return found.libraryOldestFirst
    }
}
#endif
