// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation
import SQLite3

/// CopyClip and CopyClip 2 store their text clips in an SQLite database, each in its own container.
public enum CopyClipLibraryReader {
    public static func candidateDatabaseURLs(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    )
    -> [URL] {
        ["com.fiplab.copyclip2", "com.fiplab.clipboard"].map { bundleID in
            homeDirectory.appendingPathComponent(
                "Library/Containers/\(bundleID)/Data/Library/Application Support/CopyClip/copyclip.sqlite"
            )
        }
    }

    public static var defaultDatabaseURL: URL {
        let candidates = candidateDatabaseURLs()
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) } ?? candidates[0]
    }

    public static func read(databaseAt url: URL) throws -> ClipboardAppLibrary {
        typealias Reader = ClipboardAppLibraryReader
        return try Reader.withCopy(of: url, named: "CopyClip.sqlite") { db in
            let tables = Reader.tableNames(in: db)
            let query = if tables.contains("ZCLIPPING") {
                clippingQuery(in: db, tables: tables)
            } else if tables.contains("ZCLIPITEM") {
                "SELECT ZCONTENT, ZDATE, NULL, NULL, 0 FROM ZCLIPITEM ORDER BY ZDATE DESC"
            } else if tables.contains("clips") {
                "SELECT content, created_at, NULL, NULL, 0 FROM clips ORDER BY created_at DESC"
            } else {
                throw Reader.ReadError.notRecognized
            }
            let rows = try Reader.prepare(db, query)
            defer { sqlite3_finalize(rows) }
            var found = ClipboardAppRecords()
            try Reader.collect(from: rows, into: &found) { rows in
                ClipboardAppItem(
                    pinboard: sqlite3_column_int(rows, 4) != 0 ? "Pinned in CopyClip" : nil,
                    title: Reader.text(rows, 3).flatMap { $0.isEmpty ? nil : $0 },
                    timestamp: Reader.date(from: sqlite3_column_double(rows, 1)),
                    sourceBundleID: Reader.text(rows, 2).flatMap { $0.isEmpty ? nil : $0 }
                )
            } contents: { rows in
                [.text(Reader.text(rows, 0) ?? "")]
            }
            return found.libraryOldestFirst
        }
    }

    private static func clippingQuery(in db: OpaquePointer, tables: Set<String>) -> String {
        typealias Reader = ClipboardAppLibraryReader
        let columns = Reader.columnNames(of: "ZCLIPPING", in: db)
        let knowsApps = columns.contains("ZSOURCE") && tables.contains("ZSOURCEAPP")
            && Reader.columnNames(of: "ZSOURCEAPP", in: db).isSuperset(of: ["Z_PK", "ZBUNDLE"])
        let pinned = columns.contains("ZPINNED") ? "COALESCE(c.ZPINNED, 0)" : "NULL"
        return """
        SELECT c.ZCONTENTS, c.ZDATERECORDED, \(knowsApps ? "a.ZBUNDLE" : "NULL"),
               \(columns.contains("ZDISPLAYTITLE") ? "c.ZDISPLAYTITLE" : "NULL"), \(pinned)
        FROM ZCLIPPING c \(knowsApps ? "LEFT JOIN ZSOURCEAPP a ON a.Z_PK = c.ZSOURCE" : "")
        ORDER BY \(pinned) DESC, c.ZDATERECORDED DESC
        """
    }
}
#endif
