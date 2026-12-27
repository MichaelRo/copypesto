// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation
import SQLite3

/// CleanClip stores its clips in SQLite (`Storage.sqlite`). Since 2.4 the database holds only the start of a long text
/// and a small picture: the whole content is a file in the `PrivateData` folder of a folder beside the database's.
public enum CleanClipLibraryReader {
    public static var defaultDatabaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Application Support/CleanClip/Storage.sqlite"
        )
    }

    public static func read(databaseAt url: URL) throws -> ClipboardAppLibrary {
        try read(databaseAt: url, into: ClipboardAppRecords())
    }

    static func read(databaseAt url: URL, into room: ClipboardAppRecords) throws -> ClipboardAppLibrary {
        typealias Reader = ClipboardAppLibraryReader
        let dbDir = url.deletingLastPathComponent()
        return try Reader.withCopy(of: url, named: url.lastPathComponent) { db, externalFolder in
            guard Reader.hasTables(db, ["ZHISTORYITEM", "ZHISTORYITEMCONTENT"]) else {
                throw Reader.ReadError.notRecognized
            }
            let groupNames = readGroupNames(in: db)
            let samples = Set(readGroupNames(in: db, tutorial: true).keys).subtracting(groupNames.keys)
            let query = try makeQuery(in: db)
            let rows = try Reader.prepare(db, query)
            defer { sqlite3_finalize(rows) }
            return try collectRecords(
                from: rows, folders: Folders(database: dbDir, external: externalFolder),
                groupNames: groupNames, samples: samples, into: room
            )
        }
    }

    private static func makeQuery(in db: OpaquePointer) throws -> String {
        typealias Reader = ClipboardAppLibraryReader
        let itemCols = Reader.columnNames(of: "ZHISTORYITEM", in: db)
        let contentCols = Reader.columnNames(of: "ZHISTORYITEMCONTENT", in: db)
        guard itemCols.contains("Z_PK"), contentCols.contains("ZITEM"), contentCols.contains("ZTYPE") else {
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
        let aliasExpr = itemCols.contains("ZALIAS") ? "i.ZALIAS" : "NULL"
        let metaExpr = contentCols.contains("ZMETADATA") ? "c.ZMETADATA" : "NULL"
        let valueExpr = contentCols.contains("ZVALUE") ? "c.ZVALUE" : "NULL"
        let pidExpr = contentCols.contains("ZPERSISTENTID") ? "c.ZPERSISTENTID" : "NULL"
        let wholeExpr = contentCols.contains("ZISMETADATAFULL") ? "COALESCE(c.ZISMETADATAFULL, 0)" : "NULL"
        let isUnlisted = listSource(in: db).map { " AND i.Z_PK NOT IN (SELECT \($0.items) \($0.clause))" } ?? ""
        return """
        SELECT i.Z_PK, \(appExpr), \(timeExpr), \(pinExpr), \(aliasExpr),
               c.ZTYPE, \(metaExpr), \(valueExpr), \(pidExpr), \(wholeExpr)
        FROM ZHISTORYITEM i LEFT JOIN ZHISTORYITEMCONTENT c ON c.ZITEM = i.Z_PK
        ORDER BY COALESCE(\(pinExpr), '') IN ('', '0')\(isUnlisted), \(orderTime)i.Z_PK DESC, c.Z_PK
        """
    }

    /// Which clips are in a list the person made, as SQL after `SELECT … `: `j` is the clip's place in the list `g`.
    private static func listSource(in db: OpaquePointer, tutorial: Bool = false) -> (items: String, clause: String)? {
        typealias Reader = ClipboardAppLibraryReader
        let tables = Reader.tableNames(in: db)
        guard tables.contains("ZGROUPITEM") else { return nil }
        let columns = Reader.columnNames(of: "ZGROUPITEM", in: db)
        guard columns.contains("Z_PK"), columns.contains("ZNAME"),
              let join = groupJoinTable(in: db, tables: tables) else { return nil }
        // CleanClip's own lists have a preset name; one the person called "Tutorial" has none.
        let ownList = columns.contains("ZPRESETID") ? "COALESCE(g.ZPRESETID, '')" : "LOWER(g.ZNAME)"
        let smart = columns.contains("ZISSMARTLIST") ? " AND COALESCE(g.ZISSMARTLIST, 0) = 0" : ""
        let deleted = columns.contains("ZSOFTDELETED") ? " AND COALESCE(g.ZSOFTDELETED, 0) = 0" : ""
        return ("j.\(join.items)", """
        FROM \(join.table) j JOIN ZGROUPITEM g ON g.Z_PK = j.\(join.groups)
        WHERE COALESCE(g.ZNAME, '') != ''\(smart)\(deleted)
          AND \(ownList) \(tutorial ? "= 'tutorial'" : "NOT IN ('all', 'tutorial')")
        """)
    }

    private static func readGroupNames(in db: OpaquePointer, tutorial: Bool = false) -> [Int64: String] {
        typealias Reader = ClipboardAppLibraryReader
        guard let lists = listSource(in: db, tutorial: tutorial) else { return [:] }
        let order = Reader.columnNames(of: "ZGROUPITEM", in: db).contains("ZPIN") ? "g.ZPIN, g.Z_PK" : "g.Z_PK"
        let query = "SELECT \(lists.items), g.ZNAME \(lists.clause) ORDER BY \(order)"
        guard let rows = try? Reader.prepare(db, query) else { return [:] }
        defer { sqlite3_finalize(rows) }
        var map: [Int64: String] = [:]
        while sqlite3_step(rows) == SQLITE_ROW {
            let itemPK = sqlite3_column_int64(rows, 0)
            if map[itemPK] == nil, let name = Reader.name(rows, 1) { map[itemPK] = name }
        }
        return map
    }

    private struct GroupJoin {
        let table: String
        let groups: String
        let items: String
    }

    private static func groupJoinTable(
        in db: OpaquePointer,
        tables: Set<String>
    )
    -> GroupJoin? {
        typealias Reader = ClipboardAppLibraryReader
        let candidates = tables.filter { $0.range(of: #"^Z_\d+ITEMS$"#, options: .regularExpression) != nil }.sorted()
        for name in candidates {
            let cols = Reader.columnNames(of: name, in: db)
            let groups = cols.first { $0.range(of: #"^Z_\d+GROUPS$"#, options: .regularExpression) != nil }
            let items = cols.first { $0.range(of: #"^Z_\d+ITEMS$"#, options: .regularExpression) != nil }
            if let groups, let items { return GroupJoin(table: name, groups: groups, items: items) }
        }
        return nil
    }

    private struct Folders {
        let database: URL
        let external: URL

        /// CleanClip 2.4 keeps `PrivateData` in a folder of its bundle ID, beside the database's.
        func content(named name: String) -> ClipboardAppPayload {
            let path = ["PrivateData", "HistoryItemContents", name]
            let beside = database.deletingLastPathComponent().appendingPathComponent("com.antiless.cleanclip.mac")
            let found = ClipboardAppLibraryReader.containedFile(path, inside: beside)
            return found == .leftOut(.missingFile)
                ? ClipboardAppLibraryReader.containedFile(path, inside: database) : found
        }
    }

    private static func collectRecords(
        from rows: OpaquePointer,
        folders: Folders,
        groupNames: [Int64: String],
        samples: Set<Int64>,
        into room: ClipboardAppRecords
    ) throws
    -> ClipboardAppLibrary {
        typealias Reader = ClipboardAppLibraryReader
        var found = room
        try Reader.collectPieces(from: rows, into: &found) { rows in
            let isPinned = !["", "0"].contains(Reader.text(rows, 3) ?? "")
            return ClipboardAppItem(
                pinboard: groupNames[sqlite3_column_int64(rows, 0)] ?? (isPinned ? "Pinned in CleanClip" : nil),
                title: Reader.title(rows, 4),
                timestamp: Reader.date(from: sqlite3_column_double(rows, 2)),
                sourceBundleID: Reader.text(rows, 1)
            )
        } piece: { rows in
            let isSample = samples.contains(sqlite3_column_int64(rows, 0)) && ["", "0"]
                .contains(Reader.text(rows, 3) ?? "")
            return isSample ? .leftOut(.sample) : content(from: rows, folders: folders)
        }
        return found.libraryOldestFirst
    }

    /// The whole content or nothing: a text's first 2,000 characters or a small picture is never passed off as the
    /// clip. An older library does not say whether its text is whole (`ZISMETADATAFULL`), so the
    /// text it has is taken.
    private static func content(from rows: OpaquePointer, folders: Folders) -> ClipboardAppContent {
        typealias Reader = ClipboardAppLibraryReader
        let type = Reader.text(rows, 5) ?? "public.utf8-plain-text"
        guard type != "com.antiless.cleanclip.mac.ocrtext" else { return .leftOut(.unreadable) }
        guard !ExclusionRules.concealedTypeMarkers.contains(type) else { return .leftOut(.concealed) }
        if case let .data(blob) = Reader.payload(rows, 7, externalFolder: folders.external) {
            return ClipboardAppContent(uti: type, .data(blob))
        }
        var file = ClipboardAppPayload.leftOut(.missingFile)
        if let id = Reader.text(rows, 8), isValidUUID(id), isSafeUTI(type) {
            file = folders.content(named: "\(id).\(type)")
        }
        if case .data = file { return ClipboardAppContent(uti: type, file) }

        let saysWhole = sqlite3_column_type(rows, 9) != SQLITE_NULL
        if !saysWhole || sqlite3_column_int(rows, 9) != 0,
           sqlite3_column_bytes(rows, 6) > 0, Reader.text(rows, 6) != "\u{FFFC}"
        {
            return Reader.content(rows, 6, uti: type)
        }
        return ClipboardAppContent(uti: type, file)
    }

    private static func isValidUUID(_ value: String) -> Bool {
        value.range(
            of: #"^[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$"#,
            options: .regularExpression
        ) != nil
    }

    private static func isSafeUTI(_ value: String) -> Bool {
        !value.contains("..") && value.range(
            of: #"^[A-Za-z0-9][A-Za-z0-9._-]*$"#,
            options: .regularExpression
        ) != nil
    }
}
#endif
