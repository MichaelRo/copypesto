// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation
import SQLite3

/// Alfred keeps its clipboard history in `clipboard.alfdb`, one `clipboard` table: the text in `item`, the time in
/// `ts`, the app in `app` and `apppath`, `dataType` (0 text, 1 picture, 2 file), and `dataHash` for external payloads
/// stored under `<url.path>.data/<dataHash>`.
public enum AlfredLibraryReader {
    public static var defaultDatabaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Alfred/Databases/clipboard.alfdb")
    }

    public static func read(databaseAt url: URL) throws -> ClipboardAppLibrary {
        typealias Reader = ClipboardAppLibraryReader
        let dataFolder = URL(fileURLWithPath: url.path + ".data", isDirectory: true)
        return try Reader.withCopy(of: url, named: "clipboard.alfdb") { db in
            guard Reader.hasTables(db, ["clipboard"]) else { throw Reader.ReadError.notRecognized }
            let columns = Reader.columnNames(of: "clipboard", in: db)
            guard columns.contains("item"), columns.contains("ts") else { throw Reader.ReadError.notRecognized }
            let appPathExpr = columns.contains("apppath") ? "apppath" : "NULL"
            let dataTypeExpr = columns.contains("dataType") ? "dataType" : "0"
            let dataHashExpr = columns.contains("dataHash") ? "dataHash" : "NULL"
            let query = """
            SELECT item, ts, \(appPathExpr), \(dataTypeExpr), \(dataHashExpr)
            FROM clipboard ORDER BY ts DESC
            """
            let rows = try Reader.prepare(db, query)
            defer { sqlite3_finalize(rows) }
            var found = ClipboardAppRecords()
            try Reader.collect(from: rows, into: &found) { rows in
                ClipboardAppItem(
                    timestamp: date(from: sqlite3_column_double(rows, 1)),
                    sourceBundleID: Reader.text(rows, 2).flatMap {
                        Bundle(url: URL(fileURLWithPath: $0))?.bundleIdentifier
                    }
                )
            } contents: { rows in
                [content(
                    dataType: sqlite3_column_int(rows, 3), item: Reader.text(rows, 0),
                    dataHash: Reader.text(rows, 4), dataFolder: dataFolder
                )]
            }
            return found.libraryOldestFirst
        }
    }

    /// A Unix time is past a billion seconds; one counted from 2001 (Core Data) is not.
    private static func date(from time: Double) -> Date {
        time > 1_000_000_000 && time < 4_000_000_000
            ? Date(timeIntervalSince1970: time) : Date(timeIntervalSinceReferenceDate: time)
    }

    private static func content(
        dataType: Int32,
        item: String?,
        dataHash: String?,
        dataFolder: URL
    )
    -> ClipboardAppContent {
        typealias Reader = ClipboardAppLibraryReader
        switch dataType {
        case 0:
            return .text(item ?? "")
        case 1:
            guard let dataHash else { return .leftOut(.missingFile) }
            let file = Reader.containedFile([dataHash], inside: dataFolder)
            guard let data = file.data else { return ClipboardAppContent(uti: "", file) }
            guard let uti = Reader.imageUTI(forBytes: data)
                ?? Reader.imageUTI(forExtension: (dataHash as NSString).pathExtension) else
            {
                return .leftOut(.unreadable)
            }
            return ClipboardAppContent(uti: uti, file)
        case 2:
            if let urls = fileURLsFromPlist(dataHash: dataHash, in: dataFolder) {
                return .text(FileClip.encode(urls), uti: "public.file-url")
            }
            guard let item, item.hasPrefix("/") else { return .leftOut(.unreadable) }
            return .text(URL(fileURLWithPath: item).absoluteString, uti: "public.file-url")
        default:
            return .leftOut(.unreadable)
        }
    }

    private static func fileURLsFromPlist(dataHash: String?, in dataFolder: URL) -> [URL]? {
        typealias Reader = ClipboardAppLibraryReader
        guard let dataHash, dataHash.lowercased().hasSuffix(".plist"),
              Reader.isPlainFileName(dataHash),
              let data = Reader.readExternalFile(named: dataHash, in: dataFolder),
              let paths = (try? PropertyListSerialization.propertyList(
                  from: data, options: [], format: nil
              )) as? [String] else { return nil }
        let urls: [URL] = paths.compactMap { path in
            if path.hasPrefix("file://") { return URL(string: path) }
            if path.hasPrefix("/") { return URL(fileURLWithPath: path) }
            return nil
        }
        return urls.isEmpty ? nil : urls
    }
}
#endif
