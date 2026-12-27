// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation
import SQLite3

/// Pastebot 3 keeps each pasteboard in a `<name>.pastebot` folder of its own, with an SQLite database called `sql`:
/// `general` is the history, and the others are the person's. A folder with an `ItemValueMatches.plist` is a filter
/// over the others and holds nothing itself.
public enum PastebotLibraryReader {
    static let maxPasteboards = 200
    private static let historyFolder = "general.pastebot"

    public static func documentsFolder(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    )
    -> URL {
        homeDirectory.appendingPathComponent(
            "Library/Containers/com.tapbots.Pastebot3Mac/Data/Documents", isDirectory: true
        )
    }

    public static var defaultDatabaseURL: URL {
        documentsFolder()
    }

    /// `url` is Pastebot's `Documents` folder, one `.pastebot` folder in it, or that one's `sql` file.
    public static func read(databaseAt url: URL) throws -> ClipboardAppLibrary {
        typealias Reader = ClipboardAppLibraryReader
        let chosen = url.lastPathComponent == "sql" ? url.deletingLastPathComponent() : url
        guard FileManager.default.fileExists(atPath: chosen.path) else { throw Reader.ReadError.notFound }
        let folders = chosen.pathExtension == "pastebot" ? [chosen] : try pasteboards(in: chosen)
        guard !folders.isEmpty else { throw Reader.ReadError.notRecognized }

        var bytes = 0
        for folder in folders {
            let sql = folder.appendingPathComponent("sql")
            guard isNonSymlinkRegularFile(sql) else { throw Reader.ReadError.unreadable }
            let size = Reader.databaseBytes(at: sql)
            guard size <= Reader.maxDatabaseBytes - bytes else { throw Reader.ReadError.tooLarge }
            bytes += size
        }
        var found = ClipboardAppRecords()
        var failures: [any Error] = []
        for folder in folders {
            do {
                try Reader.withCopy(of: folder.appendingPathComponent("sql"), named: "pastebot.sqlite") { db in
                    try read(db, isHistory: folder.lastPathComponent == historyFolder, into: &found)
                }
            } catch {
                failures.append(error)
                found.leaveOut(.unreadable)
            }
        }
        if failures.count == folders.count, let first = failures.first { throw first }
        return found.library
    }

    /// The person's pasteboards first and the history last, so a full import has left the oldest history out.
    private static func pasteboards(in documents: URL) throws -> [URL] {
        let fileManager = FileManager.default
        guard let names = try? fileManager.contentsOfDirectory(atPath: documents.path) else {
            throw ClipboardAppLibraryReader.ReadError.unreadable
        }
        let folders = names.filter { $0.hasSuffix(".pastebot") }.sorted()
            .map { documents.appendingPathComponent($0, isDirectory: true) }
            .filter { folder in
                let folderType = (try? fileManager.attributesOfItem(atPath: folder.path))?[.type] as? FileAttributeType
                guard folderType == .typeDirectory else { return false }
                return fileManager.fileExists(atPath: folder.appendingPathComponent("sql").path)
                    && !fileManager.fileExists(atPath: folder.appendingPathComponent("ItemValueMatches.plist").path)
            }
        guard folders.count <= maxPasteboards else { throw ClipboardAppLibraryReader.ReadError.tooLarge }
        return folders.filter { $0.lastPathComponent != historyFolder }
            + folders.filter { $0.lastPathComponent == historyFolder }
    }

    private static func isNonSymlinkRegularFile(_ sql: URL) -> Bool {
        let fileManager = FileManager.default
        let sqlType = (try? fileManager.attributesOfItem(atPath: sql.path))?[.type] as? FileAttributeType
        guard sqlType == .typeRegular else { return false }
        return ["-wal", "-shm"].allSatisfy { suffix in
            let path = sql.path + suffix
            guard fileManager.fileExists(atPath: path) else { return true }
            return (try? fileManager.attributesOfItem(atPath: path))?[.type] as? FileAttributeType == .typeRegular
        }
    }

    private static func read(_ db: OpaquePointer, isHistory: Bool, into found: inout ClipboardAppRecords) throws {
        typealias Reader = ClipboardAppLibraryReader
        guard Reader.hasTables(db, ["pasteboard", "entries", "types_data"]) else {
            throw Reader.ReadError.notRecognized
        }
        let isStarter = isHistory ? false : try isStarterPasteboard(db)
        let copied = Reader.columnNames(of: "entries", in: db).contains("created_at")
            ? "COALESCE(e.copied_at, e.created_at)" : "e.copied_at"
        let order = isHistory
            ? "\(copied) DESC"
            : "COALESCE(NULLIF(instr((SELECT entry_uuids FROM pasteboard LIMIT 1), e.uuid), 0), 1 << 40)"
        let rows = try Reader.prepare(db, """
        SELECT e.uuid, e.title, \(copied), e.source_bundle_identifier, t.type, t.data,
            (SELECT name FROM pasteboard LIMIT 1)
        FROM entries e LEFT JOIN types_data t
            ON t.entry_uuid = e.uuid AND (t.item_index = 0 OR t.type = 'public.file-url')
        ORDER BY \(order), e.uuid, t.item_index, t.id
        """)
        defer { sqlite3_finalize(rows) }
        try Reader.collectPieces(from: rows, into: &found) { rows in
            let name = Reader.name(rows, 6)
            return ClipboardAppItem(
                pinboard: isHistory ? nil : name ?? "Pasteboard in Pastebot",
                title: Reader.title(rows, 1),
                timestamp: Reader.date(from: sqlite3_column_double(rows, 2)),
                sourceBundleID: Reader.text(rows, 3).flatMap { $0.isEmpty ? nil : $0 }
            )
        } piece: { rows in
            guard !isStarter else { return .leftOut(.sample) }
            guard let type = Reader.text(rows, 4) else { return .leftOut(.unreadable) }
            let payload = Reader.payload(rows, 5, unwrapsInlineMarker: false)
            return isInsidePastebot(type: type, payload) ? .leftOut(.sample) : ClipboardAppContent(uti: type, payload)
        }
    }

    /// Pastebot fills a new install with pasteboards of its own ("Terminal", "Creative Quotes", "GIFs"). It writes
    /// each one's clips within a few thousandths of a second, which nobody copies.
    private static func isStarterPasteboard(_ db: OpaquePointer) throws -> Bool {
        let rows = try ClipboardAppLibraryReader.prepare(
            db, "SELECT COUNT(*), MAX(copied_at) - MIN(copied_at), COUNT(copied_at), MIN(copied_at) FROM entries"
        )
        defer { sqlite3_finalize(rows) }
        guard sqlite3_step(rows) == SQLITE_ROW else { throw ClipboardAppLibraryReader.ReadError.unreadable }
        let count = sqlite3_column_int(rows, 0)
        return count > 1 && sqlite3_column_int(rows, 2) == count
            && sqlite3_column_double(rows, 3) > 0 && sqlite3_column_double(rows, 1) < 0.1
    }

    private static func isInsidePastebot(type: String, _ payload: ClipboardAppPayload) -> Bool {
        guard type == "public.file-url", let data = payload.data, let text = String(data: data, encoding: .utf8) else {
            return false
        }
        return text.contains("/Pastebot.app/Contents/")
    }
}
#endif
