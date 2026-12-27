// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation
import SQLite3

/// How a version of Paste lays its library out, found by the tables in the file: the same app and file name have held
/// more than one (ADR 0011). Each gives the queries `PasteLibrarySnapshot` runs and the form of a clip's content.
struct PasteLibraryLayout {
    enum Content {
        /// Paste 4 and older: an archive of Paste's own item class.
        case archive
        /// Paste 7: a property list or JSON, compressed or not.
        case items
    }

    /// Each row: clip key, content key, content length, copy time, pinboard name, the reference to an external file
    /// if that is what the column holds, whether the pinboard is locked, and whether Paste put the clip there itself.
    let pinboards: String
    let history: String
    /// Title, source app and content of the clip `?1`, whose content is `?2`.
    let clip: String
    let content: Content

    static func find(in db: OpaquePointer) -> PasteLibraryLayout? {
        let tables = ClipboardAppLibraryReader.tableNames(in: db)
        if tables.contains("ZITEMENTITY") { return items(in: db, tables: tables) }
        guard tables.isSuperset(of: ["ZSNIPPET", "ZSNIPPETDATA", "ZSNIPPETLIST", "ZAPPLICATION", "Z_PRIMARYKEY"]),
              let join = PasteLibraryReader.joinTable(in: db) else { return nil }
        return snippets(in: db, join: join)
    }

    func representations(in content: Data) -> [PasteImportRecord.Representation]? {
        switch self.content {
        case .archive: PasteArchiveDecoder.representations(inArchive: content)
        case .items: PasteItemsDecoder.representations(in: content, limit: PasteLibraryReader.maxRecordBytes)
        }
    }

    // MARK: Paste 7

    private static func items(in db: OpaquePointer, tables: Set<String>) -> PasteLibraryLayout? {
        typealias Reader = ClipboardAppLibraryReader
        guard tables.isSuperset(of: ["ZITEMDATAENTITY", "ZLISTENTITY", "ZAPPLICATIONENTITY"]),
              Reader.columnNames(of: "ZITEMENTITY", in: db).isSuperset(of: [
                  "ZLIST", "ZSOURCEAPPLICATION", "ZDISPLAYORDERINPINBOARD", "ZCREATEDAT", "ZTIMESTAMP", "ZTITLE"
              ]),
              Reader.columnNames(of: "ZITEMDATAENTITY", in: db).isSuperset(of: ["ZITEM", "ZRAWPASTEBOARDITEMS"]) else
        {
            return nil
        }
        let listColumns = Reader.columnNames(of: "ZLISTENTITY", in: db)
        guard listColumns.isSuperset(of: ["ZNAME", "ZRAWTYPE"]) else { return nil }
        let hasIdentifier = Reader.columnNames(of: "ZITEMENTITY", in: db).contains("ZIDENTIFIER")
        let hasOrder = Reader.columnNames(of: "ZLISTMETADATAENTITY", in: db).isSuperset(of: ["ZLIST", "ZINDEX"])
        let time = "COALESCE(s.ZCREATEDAT, s.ZTIMESTAMP)"
        let isLocked = listColumns.contains("ZRAWISLOCKED") ? "COALESCE(l.ZRAWISLOCKED, 0)" : "0"
        // Whatever kind of list it is, what is locked in Paste never goes into the open history.
        let isPinboard = "(COALESCE(l.ZRAWTYPE, 0) = \(pinboardType) OR \(isLocked) != 0)"
        let columns = """
        SELECT s.Z_PK, d.Z_PK, \(byteCount(
            "d.ZRAWPASTEBOARDITEMS"
        )), \(time), l.ZNAME, \(reference("d.ZRAWPASTEBOARDITEMS")),
            \(isLocked),
            \(hasIdentifier ? "COALESCE(s.ZIDENTIFIER LIKE 'onboarding-%', 0)" : "0")
        FROM ZITEMENTITY s
        LEFT JOIN ZLISTENTITY l ON l.Z_PK = s.ZLIST
        LEFT JOIN ZITEMDATAENTITY d ON d.ZITEM = s.Z_PK
        """
        let order = hasOrder ? "(SELECT m.ZINDEX FROM ZLISTMETADATAENTITY m WHERE m.ZLIST = l.Z_PK LIMIT 1), " : ""
        return PasteLibraryLayout(
            pinboards: """
            \(columns)
            WHERE \(isPinboard)
            ORDER BY \(order)l.Z_PK, s.ZDISPLAYORDERINPINBOARD, s.Z_PK
            """,
            history: """
            \(columns)
            WHERE NOT \(isPinboard)
            ORDER BY \(time) DESC, s.Z_PK DESC
            """,
            clip: """
            SELECT s.ZTITLE, a.ZBUNDLEIDENTIFIER, d.ZRAWPASTEBOARDITEMS
            FROM ZITEMENTITY s
            LEFT JOIN ZAPPLICATIONENTITY a ON a.Z_PK = s.ZSOURCEAPPLICATION
            LEFT JOIN ZITEMDATAENTITY d ON d.Z_PK = ?2
            WHERE s.Z_PK = ?1
            """,
            content: .items
        )
    }

    private static let pinboardType = 2

    // MARK: Paste 4 and older

    private static func snippets(in db: OpaquePointer, join: PasteLibraryReader.JoinTable) -> PasteLibraryLayout {
        let snippetColumns = ClipboardAppLibraryReader.columnNames(of: "ZSNIPPET", in: db)
        let time = snippetColumns.contains("ZCREATEDAT") ? "COALESCE(s.ZCREATEDAT, s.ZTIMESTAMP)" : "s.ZTIMESTAMP"
        let isHistory = "COALESCE(l.Z_ENT = (SELECT Z_ENT FROM Z_PRIMARYKEY WHERE Z_NAME = 'PasteboardHistory'), 0)"
        let joined = """
        FROM ZSNIPPETLIST l
        JOIN \(join.table) j ON j.\(join.lists) = l.Z_PK
        JOIN ZSNIPPET s ON s.Z_PK = j.\(join.snippets)
        """
        // The first model joins only the history; a pinned clip names its pinboard itself.
        let pinned = join.holdsOnlyHistory
            ? "FROM ZSNIPPETLIST l JOIN ZSNIPPET s ON s.ZPINBOARD = l.Z_PK"
            : joined
        let columns = """
        SELECT s.Z_PK, d.Z_PK, \(byteCount(
            "d.ZPASTEBOARDITEMS"
        )), \(time), l.ZNAME, \(reference("d.ZPASTEBOARDITEMS")), 0, 0
        """
        let data = "LEFT JOIN ZSNIPPETDATA d ON d.ZSNIPPET = s.Z_PK"
        return PasteLibraryLayout(
            pinboards: """
            \(columns) \(pinned) \(data)
            WHERE \(isHistory) = 0
            ORDER BY l.ZDISPLAYORDER, s.ZDISPLAYORDERINPINBOARD, s.Z_PK
            """,
            history: """
            \(columns) \(joined) \(data)
            WHERE \(isHistory) = 1
            ORDER BY \(time) DESC, s.Z_PK DESC
            """,
            clip: """
            SELECT s.ZTITLE, a.ZBUNDLEIDENTIFIER, d.ZPASTEBOARDITEMS
            FROM ZSNIPPET s
            LEFT JOIN ZAPPLICATION a ON a.Z_PK = s.ZSOURCEAPPLICATION
            LEFT JOIN ZSNIPPETDATA d ON d.Z_PK = ?2
            WHERE s.Z_PK = ?1
            """,
            content: .archive
        )
    }

    /// `length()` of text stops at its first zero byte, and only a blob's is known without reading the value.
    private static func byteCount(_ column: String) -> String {
        "CASE typeof(\(column)) WHEN 'text' THEN length(CAST(\(column) AS BLOB)) ELSE length(\(column)) END"
    }

    private static func reference(_ column: String) -> String {
        "CASE WHEN length(\(column)) BETWEEN 2 AND 63 AND substr(\(column), 1, 1) = X'02' THEN \(column) END"
    }
}
#endif
