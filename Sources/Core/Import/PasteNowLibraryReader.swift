// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation
import SQLite3

/// PasteNow stores clips in an SQLite database (`PasteNow.sqlite`), with LZFSE-compressed pasteboard plists in
/// `ZPASTEITEMDATA` (and Core Data external files under `.PasteNow_SUPPORT/_EXTERNAL_DATA/`).
public enum PasteNowLibraryReader {
    public static var defaultDatabaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Group Containers/KAQ3M6FSM7.app.pastenow.PasteNow/Documents/PasteNow.sqlite"
        )
    }

    public static func read(databaseAt url: URL) throws -> ClipboardAppLibrary {
        typealias Reader = ClipboardAppLibraryReader
        return try Reader.withCopy(of: url, named: url.lastPathComponent) { db, externalFolder in
            guard Reader.hasTables(db, ["ZPASTEITEM"]) else {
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
        let tables = Reader.tableNames(in: db)
        let itemCols = Reader.columnNames(of: "ZPASTEITEM", in: db)
        guard itemCols.contains("Z_PK") else { throw Reader.ReadError.notRecognized }
        let titleExpr = itemCols.contains("ZTITLE") ? "i.ZTITLE" : "NULL"
        let textExpr = itemCols.contains("ZTEXT") ? "i.ZTEXT" : "NULL"
        let timeExpr = itemCols.contains("ZTIMESTAMP")
            ? "i.ZTIMESTAMP"
            : (itemCols.contains("ZUPDATEDATE") ? "i.ZUPDATEDATE" : "0")
        let orderTime = itemCols.contains("ZTIMESTAMP")
            ? "i.ZTIMESTAMP DESC, "
            : (itemCols.contains("ZUPDATEDATE") ? "i.ZUPDATEDATE DESC, " : "")
        let rtfExpr = itemCols.contains("ZRTFDATA") ? "i.ZRTFDATA" : "NULL"
        let urlExpr = itemCols.contains("ZURLDATA") ? "i.ZURLDATA" : "NULL"
        let baseUTIExpr = itemCols.contains("ZBASEUNIFORMTYPE") ? "i.ZBASEUNIFORMTYPE" : "NULL"
        let secondaryUTIExpr = itemCols.contains("ZSECONDARYUNIFORMTYPE") ? "i.ZSECONDARYUNIFORMTYPE" : "NULL"
        let thumbExpr = itemCols.contains("ZTHUMBNAILIMAGE") ? "i.ZTHUMBNAILIMAGE" : "NULL"

        let appJoin = makeAppJoin(tables: tables, itemCols: itemCols, db: db)
        let listJoin = makeListJoin(tables: tables, itemCols: itemCols, db: db)
        let dataJoin = makeDataJoin(tables: tables, itemCols: itemCols, db: db)

        return """
        SELECT i.Z_PK, \(titleExpr), \(textExpr), \(timeExpr), \(appJoin.expr),
               \(rtfExpr), \(urlExpr), \(listJoin.expr), \(baseUTIExpr), \(secondaryUTIExpr),
               \(thumbExpr), \(dataJoin.compressedExpr), \(dataJoin.dataExpr)
        FROM ZPASTEITEM i
        \(appJoin.clause)
        \(listJoin.clause)
        \(dataJoin.clause)
        ORDER BY COALESCE(\(listJoin.expr), '') IN ('', 'All'), \(orderTime)i.Z_PK DESC
        """
    }

    private static func makeAppJoin(
        tables: Set<String>,
        itemCols: Set<String>,
        db: OpaquePointer
    )
    -> (expr: String, clause: String) {
        let hasDirect = itemCols.contains("ZAPPBUNDLEID")
        if tables.contains("ZAPPLICATION"), itemCols.contains("ZAPP") {
            let appCols = ClipboardAppLibraryReader.columnNames(of: "ZAPPLICATION", in: db)
            if appCols.contains("ZBUNDLEID") {
                let expr = hasDirect ? "COALESCE(NULLIF(i.ZAPPBUNDLEID, ''), a.ZBUNDLEID)" : "a.ZBUNDLEID"
                return (expr, "LEFT JOIN ZAPPLICATION a ON a.Z_PK = i.ZAPP")
            }
        }
        return (hasDirect ? "i.ZAPPBUNDLEID" : "NULL", "")
    }

    private static func makeListJoin(
        tables: Set<String>,
        itemCols: Set<String>,
        db: OpaquePointer
    )
    -> (expr: String, clause: String) {
        guard tables.contains("ZPASTELIST"), itemCols.contains("ZLIST") else { return ("NULL", "") }
        let listCols = ClipboardAppLibraryReader.columnNames(of: "ZPASTELIST", in: db)
        guard listCols.contains("ZNAME") else { return ("NULL", "") }
        let typeFilter = listCols.contains("ZLISTTYPE") ? " AND COALESCE(l.ZLISTTYPE, 0) = 0" : ""
        return ("l.ZNAME", "LEFT JOIN ZPASTELIST l ON l.Z_PK = i.ZLIST\(typeFilter)")
    }

    private struct DataJoin {
        let compressedExpr: String
        let dataExpr: String
        let clause: String
    }

    private static func makeDataJoin(
        tables: Set<String>,
        itemCols: Set<String>,
        db: OpaquePointer
    )
    -> DataJoin {
        guard tables.contains("ZPASTEITEMDATA") else {
            return DataJoin(compressedExpr: "0", dataExpr: "NULL", clause: "")
        }
        let dataCols = ClipboardAppLibraryReader.columnNames(of: "ZPASTEITEMDATA", in: db)
        guard dataCols.contains("ZDATA") else {
            return DataJoin(compressedExpr: "0", dataExpr: "NULL", clause: "")
        }
        let compressed = dataCols.contains("ZCOMPRESSED") ? "COALESCE(d.ZCOMPRESSED, 0)" : "0"
        let clause = if itemCols.contains("ZITEMDATA"), dataCols.contains("ZPASTEITEM") {
            "LEFT JOIN ZPASTEITEMDATA d ON d.Z_PK = i.ZITEMDATA OR (i.ZITEMDATA IS NULL AND d.ZPASTEITEM = i.Z_PK)"
        } else if itemCols.contains("ZITEMDATA") {
            "LEFT JOIN ZPASTEITEMDATA d ON d.Z_PK = i.ZITEMDATA"
        } else if dataCols.contains("ZPASTEITEM") {
            "LEFT JOIN ZPASTEITEMDATA d ON d.ZPASTEITEM = i.Z_PK"
        } else {
            ""
        }
        guard !clause.isEmpty else { return DataJoin(compressedExpr: "0", dataExpr: "NULL", clause: "") }
        return DataJoin(compressedExpr: compressed, dataExpr: "d.ZDATA", clause: clause)
    }

    private static func collectRecords(
        from rows: OpaquePointer,
        externalFolder: URL
    ) throws
    -> ClipboardAppLibrary {
        typealias Reader = ClipboardAppLibraryReader
        var found = ClipboardAppRecords()
        try Reader.collect(from: rows, into: &found) { rows in
            let list = Reader.text(rows, 7) ?? ""
            return ClipboardAppItem(
                pinboard: ["", "All"].contains(list) ? nil : list,
                title: Reader.text(rows, 1).flatMap { $0.isEmpty ? nil : $0 },
                timestamp: Reader.date(from: sqlite3_column_double(rows, 3)),
                sourceBundleID: Reader.text(rows, 4).flatMap { $0.isEmpty ? nil : $0 }
            )
        } contents: { contents(from: $0, externalFolder: externalFolder) }
        return found.libraryOldestFirst
    }

    /// The small preview stands in only for a clip that has no content of its own, never for one whose file is gone.
    private static func contents(from rows: OpaquePointer, externalFolder: URL) -> [ClipboardAppContent] {
        typealias Reader = ClipboardAppLibraryReader
        let itemData = representationsFromItemData(rows: rows, externalFolder: externalFolder)
        var reps = itemData.compactMap(\.representation)
        appendColumnRepresentations(rows: rows, externalFolder: externalFolder, into: &reps)
        guard reps.isEmpty else { return reps.map { .representation($0) } }
        let isEmpty = itemData.allSatisfy { if case .leftOut(.unreadable) = $0 { true } else { false } }
        guard isEmpty, case let .data(thumb) = Reader.payload(rows, 10, externalFolder: externalFolder) else {
            return itemData
        }
        let uti = Reader.imageUTI(forBytes: thumb) ?? validImageUTI(Reader.text(rows, 9)) ?? "public.png"
        return [ClipboardAppContent(uti: uti, .data(thumb))]
    }

    private static func representationsFromItemData(
        rows: OpaquePointer,
        externalFolder: URL
    )
    -> [ClipboardAppContent] {
        typealias Reader = ClipboardAppLibraryReader
        guard case let .data(rawPayload) = Reader.payload(rows, 12, externalFolder: externalFolder) else {
            return [ClipboardAppContent(uti: "", Reader.payload(rows, 12, externalFolder: externalFolder))]
        }
        let isCompressed = sqlite3_column_int(rows, 11) == 1
        let plistData: Data
        if isCompressed {
            guard let decompressed = BoundedDecompression.decode(rawPayload, .lzfse, limit: Reader.maxValueBytes) else {
                return [.leftOut(.unreadable)]
            }
            plistData = decompressed
        } else {
            plistData = rawPayload
        }
        guard let items = (try? PropertyListSerialization.propertyList(
            from: plistData, options: [], format: nil
        )) as? [[String: Any]] else { return [] }
        return items.compactMap { entry in
            guard let uti = entry["type"] as? String, !uti.isEmpty,
                  let data = entry["data"] as? Data, !data.isEmpty, data.count <= Reader.maxValueBytes else
            {
                return nil
            }
            return ClipboardAppContent(uti: uti, .data(data))
        }
    }

    private static func appendColumnRepresentations(
        rows: OpaquePointer,
        externalFolder: URL,
        into reps: inout [PasteImportRecord.Representation]
    ) {
        typealias Reader = ClipboardAppLibraryReader
        let existing = Set(reps.map(\.uti))
        let baseType = Reader.text(rows, 8)
        if let text = Reader.text(rows, 2), !text.isEmpty {
            if baseType == "public.file-url", text.hasPrefix("/") || text.hasPrefix("file://") {
                let urlString = text.hasPrefix("file://") ? text : URL(fileURLWithPath: text).absoluteString
                let rep = PasteImportRecord.Representation(
                    uti: "public.file-url", dataBase64: Data(urlString.utf8).base64EncodedString()
                )
                if let index = reps.firstIndex(where: { $0.uti == "public.file-url" }) {
                    let current = Data(base64Encoded: reps[index].dataBase64)
                        .flatMap { String(data: $0, encoding: .utf8) }
                    if current?.hasPrefix("file:///.file/") == true { reps[index] = rep }
                } else {
                    reps.append(rep)
                }
            } else if baseType != "public.file-url", !existing.contains("public.utf8-plain-text") {
                reps.append(.init(uti: "public.utf8-plain-text", dataBase64: Data(text.utf8).base64EncodedString()))
            }
        }
        if !existing.contains("public.rtf"),
           let rtf = Reader.blob(rows, 5, externalFolder: externalFolder), !rtf.isEmpty
        {
            reps.append(.init(uti: "public.rtf", dataBase64: rtf.base64EncodedString()))
        }
        if !existing.contains("public.url"),
           let urlData = Reader.blob(rows, 6, externalFolder: externalFolder), !urlData.isEmpty
        {
            reps.append(.init(uti: "public.url", dataBase64: urlData.base64EncodedString()))
        }
    }

    private static func validImageUTI(_ candidate: String?) -> String? {
        guard let candidate else { return nil }
        let known: Set = [
            "public.png", "public.jpeg", "public.tiff", "public.heic", "com.compuserve.gif", "public.gif", "public.webp"
        ]
        return known.contains(candidate) ? candidate : nil
    }
}
#endif
