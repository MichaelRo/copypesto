// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation
import SQLite3

/// PastePal stores clips in a CoreData store (`PastePal2.sqlite`, `PastePal.sqlite` or `Model.sqlite`) and its pictures
/// as files, in an `Images` folder beside the store's own.
public enum PastePalLibraryReader {
    public static var defaultDatabaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Containers/com.onmyway133.PastePal/Data/Library/Application Support/PastePal/PastePal2.sqlite"
        )
    }

    public static func read(databaseAt url: URL) throws -> ClipboardAppLibrary {
        typealias Reader = ClipboardAppLibraryReader
        let dbDir = url.deletingLastPathComponent()
        return try Reader.withCopy(of: url, named: url.lastPathComponent) { db, externalFolder in
            let tables = Reader.tableNames(in: db)
            if tables.contains("ZCDCLIPBOARDITEM") {
                return try readModern(db: db, tables: tables, dbDir: dbDir, externalFolder: externalFolder)
            }
            if tables.contains("ZPASTEDITEM") {
                return try readLegacy(db: db)
            }
            throw Reader.ReadError.notRecognized
        }
    }

    private static func readModern(
        db: OpaquePointer,
        tables: Set<String>,
        dbDir: URL,
        externalFolder: URL
    ) throws
    -> ClipboardAppLibrary {
        typealias Reader = ClipboardAppLibraryReader
        let cols = Reader.columnNames(of: "ZCDCLIPBOARDITEM", in: db)
        guard cols.contains("Z_PK") else { throw Reader.ReadError.notRecognized }
        let query = makeModernQuery(cols: cols, tables: tables, db: db)
        let rows = try Reader.prepare(db, query)
        defer { sqlite3_finalize(rows) }
        var found = ClipboardAppRecords()
        try Reader.collect(from: rows, into: &found) { rows in
            let isPinned = sqlite3_column_int(rows, 3) != 0
            return ClipboardAppItem(
                pinboard: Reader.text(rows, 12).flatMap { $0.isEmpty ? nil : $0 }
                    ?? (isPinned ? "Pinned in PastePal" : nil),
                title: Reader.text(rows, 4).flatMap { $0.isEmpty ? nil : $0 },
                timestamp: Reader.date(from: sqlite3_column_double(rows, 1)),
                sourceBundleID: Reader.text(rows, 2).flatMap { $0.isEmpty ? nil : $0 }
            )
        } contents: { contents(from: $0, dbDir: dbDir, externalFolder: externalFolder) }
        return found.libraryOldestFirst
    }

    private static func makeModernQuery(
        cols: Set<String>,
        tables: Set<String>,
        db: OpaquePointer
    )
    -> String {
        typealias Reader = ClipboardAppLibraryReader
        func col(_ name: String) -> String {
            cols.contains(name) ? "i.\(name)" : "NULL"
        }
        let createdExpr = cols.contains("ZCREATEDAT") ? "i.ZCREATEDAT" : "0"
        let pinnedExpr = cols.contains("ZISPINNED") ? "COALESCE(i.ZISPINNED, 0)" : "0"
        let orderClause = cols.contains("ZCREATEDAT") ? "i.ZCREATEDAT DESC, i.Z_PK DESC" : "i.Z_PK DESC"
        let whereClause = cols.contains("ZMARKEDDELETE") ? "WHERE COALESCE(i.ZMARKEDDELETE, 0) = 0" : ""

        let blobJoin = makeBlobJoin(cols: cols, tables: tables, db: db)
        let colJoin = makeCollectionJoin(cols: cols, tables: tables, db: db)

        return """
        SELECT \(col("ZSTRING")), \(createdExpr), \(col("ZAPPBUNDLEID")),
               \(pinnedExpr),
               \(col("ZNAME")), \(col("ZPBTYPE")), \(col("ZITEMTYPE")),
               \(col("ZCONTENTFILEURL")), \(col("ZCONTENTIMAGEFILEURL")),
               \(col("ZCONTENTLINKURL")), \(col("ZCONTENTRICHTEXTDATA")),
               \(blobJoin.expr), \(colJoin.expr)
        FROM ZCDCLIPBOARDITEM i
        \(blobJoin.clause)
        \(colJoin.clause)
        \(whereClause)
        ORDER BY COALESCE(\(colJoin.expr), '') = '' AND \(pinnedExpr) = 0, \(orderClause)
        """
    }

    private static func makeBlobJoin(
        cols: Set<String>,
        tables: Set<String>,
        db: OpaquePointer
    )
    -> (expr: String, clause: String) {
        guard tables.contains("ZCDBLOB") else { return ("NULL", "") }
        let blobCols = ClipboardAppLibraryReader.columnNames(of: "ZCDBLOB", in: db)
        guard blobCols.contains("ZDATA") else { return ("NULL", "") }
        if cols.contains("ZBLOB"), blobCols.contains("ZITEM") {
            return ("b.ZDATA", "LEFT JOIN ZCDBLOB b ON b.Z_PK = i.ZBLOB OR (i.ZBLOB IS NULL AND b.ZITEM = i.Z_PK)")
        }
        if cols.contains("ZBLOB") {
            return ("b.ZDATA", "LEFT JOIN ZCDBLOB b ON b.Z_PK = i.ZBLOB")
        }
        if blobCols.contains("ZITEM") {
            return ("b.ZDATA", "LEFT JOIN ZCDBLOB b ON b.ZITEM = i.Z_PK")
        }
        return ("NULL", "")
    }

    private static func makeCollectionJoin(
        cols: Set<String>,
        tables: Set<String>,
        db: OpaquePointer
    )
    -> (expr: String, clause: String) {
        guard tables.contains("ZCDCOLLECTION"), cols.contains("ZCOLLECTIONID") else { return ("NULL", "") }
        let colCols = ClipboardAppLibraryReader.columnNames(of: "ZCDCOLLECTION", in: db)
        guard colCols.contains("ZID"), colCols.contains("ZNAME") else { return ("NULL", "") }
        return ("c.ZNAME", "LEFT JOIN ZCDCOLLECTION c ON c.ZID = i.ZCOLLECTIONID")
    }

    private static func contents(from rows: OpaquePointer, dbDir: URL, externalFolder: URL) -> [ClipboardAppContent] {
        typealias Reader = ClipboardAppLibraryReader
        var found: [ClipboardAppContent] = []
        switch Reader.payload(rows, 11, externalFolder: externalFolder) {
        case let .data(blob):
            if let uti = blobUTI(data: blob, pbType: Reader.text(rows, 5), itemType: Reader.text(rows, 6)) {
                found.append(ClipboardAppContent(uti: uti, .data(blob)))
            }
        case let .leftOut(reason): found.append(.leftOut(reason))
        }
        if let imagePath = Reader.text(rows, 8), !imagePath.isEmpty {
            found.append(image(at: imagePath, dbDir: dbDir))
        }
        if let fileRaw = Reader.text(rows, 7), let fileURL = normalizedFileURL(fileRaw) {
            found.append(.text(fileURL, uti: "public.file-url"))
        }
        if let linkRaw = Reader.text(rows, 9) {
            found.append(.text(linkRaw, uti: "public.url"))
        }
        found.append(ClipboardAppContent(
            uti: "public.rtf", Reader.payload(rows, 10, externalFolder: externalFolder)
        ))
        if let text = Reader.text(rows, 0) {
            found.append(.text(text))
        }
        return found
    }

    private static func blobUTI(data: Data, pbType: String?, itemType: String?) -> String? {
        if let detected = ClipboardAppLibraryReader.imageUTI(forBytes: data) { return detected }
        if let pbType, !pbType.isEmpty, pbType.contains(".") { return pbType }
        if itemType?.lowercased() == "image" { return "public.png" }
        if String(data: data, encoding: .utf8) != nil { return "public.utf8-plain-text" }
        return nil
    }

    /// A picture named by its full address or by its place in the library's folder. An address that leads out of that
    /// folder counts only for its file name, looked up in the `Images` folder beside it: a library restored from
    /// another Mac still names the old one's folders.
    private static func image(at rawPath: String, dbDir: URL) -> ClipboardAppContent {
        typealias Reader = ClipboardAppLibraryReader
        let path = rawPath.hasPrefix("file://") ? URL(string: rawPath)?.path ?? "" : rawPath
        let parts = path.split(separator: "/").map(String.init)
        guard let leaf = parts.last, parts.allSatisfy(Reader.isPlainFileName),
              let uti = Reader.imageUTI(forExtension: (leaf as NSString).pathExtension) else
        {
            return .leftOut(.missingFile)
        }
        let isAddress = path.hasPrefix("/")
        let inside = isAddress ? relativeComponents(of: URL(fileURLWithPath: path), inside: dbDir) : parts
        var found = inside.map { Reader.containedFile($0, inside: dbDir) } ?? .leftOut(.missingFile)
        if found == .leftOut(.missingFile), isAddress, parts.dropLast().last == "Images" {
            found = Reader.containedFile(["Images", leaf], inside: dbDir.deletingLastPathComponent())
        }
        return ClipboardAppContent(uti: found.data.flatMap(Reader.imageUTI(forBytes:)) ?? uti, found)
    }

    private static func relativeComponents(of fileURL: URL, inside rootDir: URL) -> [String]? {
        let rootPath = rootDir.standardizedFileURL.path
        let targetPath = fileURL.standardizedFileURL.path
        guard targetPath.hasPrefix(rootPath + "/") else { return nil }
        let tail = String(targetPath.dropFirst(rootPath.count + 1))
        let parts = tail.split(separator: "/").map(String.init)
        return parts.isEmpty ? nil : parts
    }

    private static func normalizedFileURL(_ raw: String) -> String? {
        guard !raw.isEmpty else { return nil }
        if raw.hasPrefix("file://") { return raw }
        if raw.hasPrefix("/") { return URL(fileURLWithPath: raw).absoluteString }
        return nil
    }

    private static func readLegacy(db: OpaquePointer) throws -> ClipboardAppLibrary {
        typealias Reader = ClipboardAppLibraryReader
        let cols = Reader.columnNames(of: "ZPASTEDITEM", in: db)
        guard cols.contains("Z_PK"), cols.contains("ZTEXT") else { throw Reader.ReadError.notRecognized }
        let dateExpr = cols.contains("ZDATE") ? "ZDATE" : "0"
        let bundleExpr = cols.contains("ZSOURCEAPPBUNDLEIDENTIFIER") ? "ZSOURCEAPPBUNDLEIDENTIFIER" : "NULL"
        let pinExpr = cols.contains("ZISPINNED") ? "ZISPINNED" : "0"
        let orderClause = cols.contains("ZDATE") ? "ZDATE DESC, Z_PK DESC" : "Z_PK DESC"
        let rows = try Reader.prepare(db, """
        SELECT Z_PK, ZTEXT, \(dateExpr), \(bundleExpr), \(pinExpr)
        FROM ZPASTEDITEM ORDER BY COALESCE(\(pinExpr), 0) = 0, \(orderClause)
        """)
        defer { sqlite3_finalize(rows) }
        var found = ClipboardAppRecords()
        try Reader.collect(from: rows, into: &found) { rows in
            ClipboardAppItem(
                pinboard: sqlite3_column_int(rows, 4) != 0 ? "Pinned in PastePal" : nil,
                timestamp: Reader.date(from: sqlite3_column_double(rows, 2)), sourceBundleID: Reader.text(rows, 3)
            )
        } contents: { rows in
            [.text(Reader.text(rows, 1) ?? "")]
        }
        return found.libraryOldestFirst
    }
}
#endif
