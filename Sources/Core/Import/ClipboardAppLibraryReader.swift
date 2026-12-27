// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation
import SQLite3

/// What a reader found in another clipboard app's library: the clips, and how many entries stay out and why.
public struct ClipboardAppLibrary: Sendable {
    public let records: [PasteImportRecord]
    public let leftOut: ImportLeftOut

    public init(records: [PasteImportRecord], leftOut: ImportLeftOut = ImportLeftOut()) {
        self.records = records
        self.leftOut = leftOut
    }

    public var skipped: Int {
        leftOut.total
    }
}

/// Shared by the readers of other clipboard apps' SQLite libraries (ADR 0011). Like the Paste reader, they work on a
/// copy, open it read-only, bound what they read, and write nowhere but a temporary folder they remove afterwards, so a
/// running app is never disturbed and its library is never opened for writing. Both layouts come from the apps' own
/// data models and are checked for before they are read: a file that does not look like theirs is `notRecognized`.
public enum ClipboardAppLibraryReader {
    public enum ReadError: Error, Equatable {
        case notFound
        case tooLarge
        case notRecognized
        case unreadable
        /// The app's older file, which it moves to the format Pesto reads when its newer version is opened.
        case needsUpdate
    }

    public static let maxDatabaseBytes = 1_000_000_000
    public static let maxRecords = 20_000
    public static let maxValueBytes = 50_000_000
    /// What the clips of one library may add up to. They are all in memory until they are imported.
    public static let maxPayloadBytes = 500_000_000
    static let inlineMarker: UInt8 = 0x01
    static let maxShortTextBytes = 16_000
    private static let maxTitleLength = 1000

    static func withCopy<Result>(
        of url: URL, named name: String, fileManager: FileManager = .default,
        _ body: (OpaquePointer) throws -> Result
    )
    throws -> Result {
        try withCopy(of: url, named: name, fileManager: fileManager) { db, _ in
            try body(db)
        }
    }

    static func withCopy<Result>(
        of url: URL, named name: String, fileManager: FileManager = .default,
        _ body: (OpaquePointer, URL) throws -> Result
    )
    throws -> Result {
        // The file is copied and opened by name, so a link is followed here once, and what it leads to must be a plain
        // file: a pipe would hold the copy up, and a link among the copies would open the original.
        let url = url.resolvingSymlinksInPath()
        guard fileManager.fileExists(atPath: url.path) else { throw ReadError.notFound }
        let sidecars = ["-wal", "-shm"].map { URL(fileURLWithPath: url.path + $0) }
            .filter { fileManager.fileExists(atPath: $0.path) }
        guard ([url] + sidecars).allSatisfy({ isRegularFile($0, fileManager: fileManager) }) else {
            throw ReadError.unreadable
        }
        guard databaseBytes(at: url, fileManager: fileManager) <= maxDatabaseBytes else { throw ReadError.tooLarge }
        let folder = fileManager.temporaryDirectory
            .appendingPathComponent("\(PestoTempFolders.importPrefix)\(UUID().uuidString)")
        try fileManager.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        PestoTempFolders.hold(folder)
        defer { PestoTempFolders.remove(folder) }
        let copy = folder.appendingPathComponent(name)
        do {
            try fileManager.copyItem(at: url, to: copy)
            for sidecar in sidecars {
                let suffix = sidecar.path.dropFirst(url.path.count)
                try fileManager.copyItem(at: sidecar, to: URL(fileURLWithPath: copy.path + suffix))
            }
        } catch {
            throw ReadError.unreadable
        }
        do {
            return try BoundedSQLite.withDatabase(at: copy) { db in
                try body(db, PasteExternalPayload.folder(besideDatabaseAt: url))
            }
        } catch BoundedSQLite.Failure.cannotOpen {
            throw ReadError.unreadable
        }
    }

    /// The size of a database with the files SQLite keeps beside it.
    static func databaseBytes(at url: URL, fileManager: FileManager = .default) -> Int {
        ["", "-wal", "-shm"].reduce(0) { sum, suffix in
            let size = (try? fileManager.attributesOfItem(atPath: url.path + suffix))?[.size] as? Int
            return sum.addingReportingOverflow(size ?? 0).overflow ? .max : sum + (size ?? 0)
        }
    }

    private static func isRegularFile(_ url: URL, fileManager: FileManager = .default) -> Bool {
        (try? fileManager.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeRegular
    }

    static func tableNames(in db: OpaquePointer) -> Set<String> {
        var statement: OpaquePointer?
        // A virtual table says "table" too, and reading one runs code of its own.
        let tables = "SELECT name FROM sqlite_master WHERE type = 'table' AND sql LIKE 'CREATE TABLE%'"
        guard sqlite3_prepare_v2(db, tables, -1, &statement, nil) == SQLITE_OK, let rows = statement else { return [] }
        defer { sqlite3_finalize(rows) }
        var found = Set<String>()
        while sqlite3_step(rows) == SQLITE_ROW {
            if let text = text(rows, 0) { found.insert(text) }
        }
        return found
    }

    static func hasTables(_ db: OpaquePointer, _ names: [String]) -> Bool {
        let found = tableNames(in: db)
        return names.allSatisfy(found.contains)
    }

    static func columnNames(of table: String, in db: OpaquePointer) -> Set<String> {
        guard table.range(of: #"^[A-Za-z_][A-Za-z0-9_]*$"#, options: .regularExpression) != nil else {
            return []
        }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(\"\(table)\")", -1, &statement, nil) == SQLITE_OK,
              let rows = statement else { return [] }
        defer { sqlite3_finalize(rows) }
        var columns = Set<String>()
        while sqlite3_step(rows) == SQLITE_ROW {
            if let name = text(rows, 1) { columns.insert(name) }
        }
        return columns
    }

    static func prepare(_ db: OpaquePointer, _ query: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK, let rows = statement else {
            throw ReadError.notRecognized
        }
        return rows
    }

    /// Steps through rows that each hold one whole clip.
    static func collect(
        from rows: OpaquePointer, into found: inout ClipboardAppRecords,
        item: (OpaquePointer) -> ClipboardAppItem, contents: (OpaquePointer) -> [ClipboardAppContent]
    ) throws {
        try eachRow(of: rows) {
            guard !found.isFull else { return found.leaveOut(.overBudget) }
            add(item(rows), autoreleasepool { contents(rows) }, to: &found)
        }
    }

    /// Steps through rows that each hold one piece of a clip. Column 0 says which clip, and a clip's rows come one
    /// after the other, so only one clip's pieces are held besides the ones already gathered.
    static func collectPieces(
        from rows: OpaquePointer, into found: inout ClipboardAppRecords,
        item: (OpaquePointer) -> ClipboardAppItem, piece: (OpaquePointer) -> ClipboardAppContent,
        completing: (String, [ClipboardAppContent]) -> [ClipboardAppContent] = { $1 }
    ) throws {
        var current: (key: String, item: ClipboardAppItem)?
        var pieces: [ClipboardAppContent] = []
        var bytes = 0
        var pieceLimitExceeded = false
        func finish() {
            guard let current else { return }
            guard !found.isFull else { return found.leaveOut(.overBudget) }
            guard !pieceLimitExceeded, bytes <= found.remainingBytes else {
                if bytes > found.maxBytes || pieceLimitExceeded {
                    found.leaveOut(.tooLarge)
                } else {
                    found.leaveOutOverBudget()
                }
                return
            }
            add(current.item, completing(current.key, pieces), to: &found)
        }
        try eachRow(of: rows) {
            guard let key = text(rows, 0) else { return }
            if key != current?.key {
                finish()
                current = (key, item(rows))
                (pieces, bytes, pieceLimitExceeded) = ([], 0, false)
            }
            guard !found.isFull, !pieceLimitExceeded, bytes <= found.remainingBytes else { return }
            guard pieces.count < PasteItemsDecoder.maxItems else {
                pieceLimitExceeded = true
                return
            }
            let next = autoreleasepool { piece(rows) }
            if case let .representation(representation) = next { bytes += representation.dataBase64.utf8.count / 4 * 3 }
            pieces.append(next)
        }
        finish()
    }

    /// Adds a clip made of what could be read of it, or counts it under the first thing that kept its content out.
    static func add(_ item: ClipboardAppItem, _ contents: [ClipboardAppContent], to found: inout ClipboardAppRecords) {
        let reasons = contents.compactMap { content in
            if case let .leftOut(reason) = content { reason } else { nil }
        }
        guard !reasons.contains(.concealed) else { return found.leaveOut(.concealed) }
        let representations = onePerType(contents.compactMap(\.representation))
        guard representations.isEmpty else {
            return found.add(PasteImportRecord(
                pinboard: item.pinboard, title: item.title, timestamp: item.timestamp,
                sourceBundleID: item.sourceBundleID, representations: representations
            ))
        }
        found.leaveOut(reasons.first { $0 != .unreadable } ?? .unreadable)
    }

    /// A copy of several files is a piece per file, and Pesto keeps such a clip as one list. Of any other type the
    /// first piece counts.
    private static func onePerType(
        _ representations: [PasteImportRecord.Representation]
    )
    -> [PasteImportRecord.Representation] {
        let fileType = "public.file-url"
        var seen = Set<String>()
        let files = representations.filter { $0.uti == fileType }
        return representations.compactMap { representation in
            guard seen.insert(representation.uti).inserted else { return nil }
            guard representation.uti == fileType, files.count > 1 else { return representation }
            let urls = files.compactMap { Data(base64Encoded: $0.dataBase64) }
                .compactMap { String(data: $0, encoding: .utf8) }.flatMap(FileClip.urls)
            guard !urls.isEmpty else { return representation }
            return .init(uti: fileType, dataBase64: Data(FileClip.encode(urls).utf8).base64EncodedString())
        }
    }

    private static func eachRow(of rows: OpaquePointer, _ body: () -> Void) throws {
        var status = sqlite3_step(rows)
        while status == SQLITE_ROW {
            body()
            status = sqlite3_step(rows)
        }
        guard status == SQLITE_DONE else { throw ReadError.unreadable }
    }

    /// A short value: a key, a type, an address. One that is longer than any of those is no value.
    static func text(_ statement: OpaquePointer, _ column: Int32, limit: Int = maxShortTextBytes) -> String? {
        guard let bytes = sqlite3_column_text(statement, column),
              Int(sqlite3_column_bytes(statement, column)) <= limit else { return nil }
        return String(cString: bytes)
    }

    /// The name of a list or a clip, cleaned and cut as one from a file is. Nil when nothing is left of it.
    static func name(_ statement: OpaquePointer, _ column: Int32, maxLength: Int = CollectionFilePolicy.maxNameLength)
        -> String?
    {
        guard let bytes = sqlite3_column_text(statement, column) else { return nil }
        let count = min(Int(sqlite3_column_bytes(statement, column)), maxShortTextBytes)
        let value = UnsafeBufferPointer(start: bytes, count: count)
        // The cut can fall inside a character, which is at most four bytes long.
        let start = (0..<4).lazy.compactMap { String(bytes: value.dropLast($0), encoding: .utf8) }.first ?? ""
        let cleaned = CollectionFilePolicy.sanitizedName(start, maxLength: maxLength)
        return cleaned.isEmpty ? nil : cleaned
    }

    static func title(_ statement: OpaquePointer, _ column: Int32) -> String? {
        name(statement, column, maxLength: maxTitleLength)
    }

    /// A column that holds a clip's own text.
    static func content(
        _ statement: OpaquePointer, _ column: Int32, uti: String = "public.utf8-plain-text"
    )
    -> ClipboardAppContent {
        guard Int(sqlite3_column_bytes(statement, column)) <= maxValueBytes else { return .leftOut(.tooLarge) }
        return .text(text(statement, column, limit: maxValueBytes) ?? "", uti: uti)
    }

    static func blob(
        _ statement: OpaquePointer,
        _ column: Int32,
        externalFolder: URL? = nil,
        unwrapsInlineMarker: Bool = true,
        limit: Int = maxValueBytes
    )
    -> Data? {
        payload(
            statement, column, externalFolder: externalFolder, unwrapsInlineMarker: unwrapsInlineMarker, limit: limit
        ).data
    }

    static func payload(
        _ statement: OpaquePointer,
        _ column: Int32,
        externalFolder: URL? = nil,
        unwrapsInlineMarker: Bool = true,
        limit: Int = maxValueBytes
    )
    -> ClipboardAppPayload {
        guard let bytes = sqlite3_column_blob(statement, column) else { return .leftOut(.unreadable) }
        let count = Int(sqlite3_column_bytes(statement, column))
        guard count > 0 else { return .leftOut(.unreadable) }
        let firstByte = bytes.load(as: UInt8.self)
        if count < 64, firstByte == PasteExternalPayload.externalMarker {
            let value = Data(bytes: bytes, count: count)
            if let fileName = PasteExternalPayload.fileName(in: value) {
                guard let externalFolder else { return .leftOut(.missingFile) }
                return containedFile([fileName], inside: externalFolder, limit: limit)
            }
            if value.dropFirst().contains(0) { return .leftOut(.unreadable) }
        }
        if unwrapsInlineMarker, firstByte == inlineMarker {
            guard count > 1 else { return .leftOut(.unreadable) }
            guard count - 1 <= limit else { return .leftOut(.tooLarge) }
            return .data(Data(bytes: bytes.advanced(by: 1), count: count - 1))
        }
        guard count <= limit else { return .leftOut(.tooLarge) }
        return .data(Data(bytes: bytes, count: count))
    }

    static func isPlainFileName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".."
            && !name.contains("/") && !name.contains("\\") && !name.contains("\0")
    }

    static func readExternalFile(named fileName: String, in folder: URL, limit: Int = maxValueBytes) -> Data? {
        readContainedFile(relativeComponents: [fileName], inside: folder, limit: limit)
    }

    static func readContainedFile(
        relativeComponents: [String],
        inside rootFolder: URL,
        limit: Int = maxValueBytes
    )
    -> Data? {
        containedFile(relativeComponents, inside: rootFolder, limit: limit).data
    }

    /// A plain file under `rootFolder`, reached one component at a time without following a link, and opened without
    /// waiting, so a pipe with nobody writing to it cannot hold the import up.
    static func containedFile(
        _ relativeComponents: [String], inside rootFolder: URL, limit: Int = maxValueBytes
    )
    -> ClipboardAppPayload {
        guard let last = relativeComponents.last, relativeComponents.allSatisfy(isPlainFileName) else {
            return .leftOut(.missingFile)
        }
        var dirFD = Darwin.open(rootFolder.path, O_RDONLY | O_DIRECTORY)
        guard dirFD >= 0 else { return .leftOut(.missingFile) }
        for component in relativeComponents.dropLast() {
            let nextFD = Darwin.openat(dirFD, component, O_RDONLY | O_NOFOLLOW | O_DIRECTORY)
            close(dirFD)
            guard nextFD >= 0 else { return .leftOut(.missingFile) }
            dirFD = nextFD
        }
        let fileFD = Darwin.openat(dirFD, last, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        close(dirFD)
        guard fileFD >= 0 else { return .leftOut(.missingFile) }
        let handle = FileHandle(fileDescriptor: fileFD, closeOnDealloc: true)
        var info = stat()
        guard fstat(fileFD, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_size > 0 else {
            return .leftOut(.missingFile)
        }
        guard Int(info.st_size) <= limit else { return .leftOut(.tooLarge) }
        guard let data = try? handle.read(upToCount: limit + 1), !data.isEmpty else { return .leftOut(.missingFile) }
        return data.count <= limit ? .data(data) : .leftOut(.tooLarge)
    }

    static func imageUTI(forExtension ext: String) -> String? {
        switch ext.lowercased() {
        case "tiff", "tif": "public.tiff"
        case "png": "public.png"
        case "jpg", "jpeg": "public.jpeg"
        case "gif": "com.compuserve.gif"
        case "heic": "public.heic"
        case "webp": "public.webp"
        default: nil
        }
    }

    static func imageUTI(forBytes data: Data) -> String? {
        guard data.count >= 4 else { return nil }
        let head = [UInt8](data.prefix(12))
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "public.png" }
        if head.starts(with: [0xFF, 0xD8, 0xFF]) { return "public.jpeg" }
        if head.starts(with: [0x47, 0x49, 0x46, 0x38]) { return "com.compuserve.gif" }
        if head.starts(with: [0x49, 0x49, 0x2A, 0x00]) || head.starts(with: [0x4D, 0x4D, 0x00, 0x2A]) {
            return "public.tiff"
        }
        if head.count >= 12,
           head[0...3] == [0x52, 0x49, 0x46, 0x46],
           head[8...11] == [0x57, 0x45, 0x42, 0x50]
        {
            return "public.webp"
        }
        if head.count >= 12,
           head[4...7] == [0x66, 0x74, 0x79, 0x70],
           let brand = String(bytes: head[8...11], encoding: .ascii),
           brand.hasPrefix("hei") || brand == "mif1"
        {
            return "public.heic"
        }
        return nil
    }

    static func date(from rawTime: Double) -> Date {
        rawTime > 1_000_000_000
            ? Date(timeIntervalSince1970: rawTime)
            : (rawTime > 0 ? Date(timeIntervalSinceReferenceDate: rawTime) : .now)
    }
}
#endif
