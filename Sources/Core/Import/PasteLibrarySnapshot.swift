// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation
import SQLite3

/// A read-only copy of a Paste library that is read in pieces: first only each clip's size and date, to plan the
/// import (`plan`), then the clips themselves a few at a time (`batch`). Nothing of the library is held in memory
/// between calls, so a library of any size costs one batch. The copy sits in a temporary folder until `discard()` or
/// the end of the snapshot, and the original is never opened for writing (ADR 0011).
public actor PasteLibrarySnapshot: ImportRecordSource {
    public static let batchRecords = 64
    public static let batchBytes = 16_000_000

    private static let folderPrefix = PestoTempFolders.pasteImportPrefix
    private static let staleAfter: TimeInterval = 86_400

    private let folder: URL
    private var isDiscarded = false
    private let layout: PasteLibraryLayout
    /// Paste's external-data folder, read in place and read-only: pictures and files are not copied with the database,
    /// which could double the disk the import needs. Nil when the library has none.
    private let externalFolder: URL?

    private init(folder: URL, layout: PasteLibraryLayout, externalFolder: URL?) {
        self.folder = folder
        self.layout = layout
        self.externalFolder = externalFolder
    }

    deinit {
        PestoTempFolders.remove(folder)
    }

    public static func open(
        databaseAt url: URL,
        temporaryDirectory: URL = FileManager.default.temporaryDirectory
    ) throws
    -> PasteLibrarySnapshot {
        let fileManager = FileManager.default
        let url = url.resolvingSymlinksInPath()
        guard fileManager.fileExists(atPath: url.path) else { throw PasteLibraryReader.ReadError.notFound }
        let suffixes = ["-wal", "-shm"].filter { fileManager.fileExists(atPath: url.path + $0) }
        let copied = ([""] + suffixes).map { try? fileManager.attributesOfItem(atPath: url.path + $0) }
        guard copied.allSatisfy({ $0?[.type] as? FileAttributeType == .typeRegular }),
              let size = copied.first??[.size] as? Int else
        {
            throw PasteLibraryReader.ReadError.unreadable
        }
        removeStaleFolders(in: temporaryDirectory, fileManager: fileManager)
        try requireSpace(
            for: size + suffixes.reduce(0) { $0 + fileSize(URL(fileURLWithPath: url.path + $1), fileManager) },
            in: temporaryDirectory
        )

        let folder = temporaryDirectory.appendingPathComponent("\(folderPrefix)\(UUID().uuidString)")
        try fileManager.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        PestoTempFolders.hold(folder)
        let copy = folder.appendingPathComponent("Paste.db")
        do {
            try fileManager.copyItem(at: url, to: copy)
            for suffix in suffixes {
                try fileManager.copyItem(
                    at: URL(fileURLWithPath: url.path + suffix), to: URL(fileURLWithPath: copy.path + suffix)
                )
            }
        } catch {
            PestoTempFolders.remove(folder)
            throw PasteLibraryReader.ReadError.unreadable
        }
        do {
            guard let layout = try BoundedSQLite.withDatabase(at: copy, PasteLibraryLayout.find) else {
                throw PasteLibraryReader.ReadError.notAPasteLibrary
            }
            return PasteLibrarySnapshot(
                folder: folder, layout: layout, externalFolder: PasteExternalPayload.folder(besideDatabaseAt: url)
            )
        } catch {
            PestoTempFolders.remove(folder)
            throw error as? PasteLibraryReader.ReadError ?? .unreadable
        }
    }

    public func discard() {
        isDiscarded = true
        PestoTempFolders.remove(folder)
    }

    /// The copy is opened for each call and closed after it, so the actor holds no database handle between calls.
    private func withDatabase<Result>(_ body: (OpaquePointer) throws -> Result) throws -> Result {
        guard !isDiscarded else { throw PasteLibraryReader.ReadError.unreadable }
        do {
            return try BoundedSQLite.withDatabase(at: folder.appendingPathComponent("Paste.db"), body)
        } catch BoundedSQLite.Failure.cannotOpen {
            throw PasteLibraryReader.ReadError.unreadable
        }
    }

    /// Reads each clip's size and date, pinboards first and then history newest first, and returns the clips the cap
    /// and the retention setting leave room for. Only small columns are read: `length()` of a payload does not load it.
    public func plan(
        cap: ImportCap = .perImport,
        retention: RetentionPolicy,
        existing: [ExistingClip] = [],
        now: Date = .now
    ) throws
    -> PasteImportPlan {
        var planner = PasteImportPlanner(cap: cap)
        let external = externalFolder
        try withDatabase { db in
            try Self.rows(in: db, sql: layout.pinboards, externalFolder: external) { planner.addPinboard($0) }
            try Self.rows(in: db, sql: layout.history, externalFolder: external) { planner.addHistory($0) }
        }
        return planner.plan(retention: retention, existing: existing, now: now)
    }

    /// The clips of `entries`, in order. A clip whose payload cannot be read is counted, not returned. A compressed
    /// clip can be far larger than the plan knows, so it stops once what it decoded passes a group's bytes.
    public func batch(for entries: ArraySlice<PasteImportPlan.Entry>) throws -> ImportBatch {
        try withDatabase { try batch(for: entries, in: $0) }
    }

    private func batch(for entries: ArraySlice<PasteImportPlan.Entry>, in db: OpaquePointer) throws -> ImportBatch {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, layout.clip, -1, &statement, nil) == SQLITE_OK, let rows = statement else {
            throw PasteLibraryReader.ReadError.notAPasteLibrary
        }
        defer { sqlite3_finalize(rows) }
        var records: [PasteImportRecord] = []
        var undecodable = 0
        var read = 0
        var bytes = 0
        for entry in entries where bytes < Self.batchBytes {
            read += 1
            sqlite3_reset(rows)
            sqlite3_bind_int64(rows, 1, entry.snippetKey)
            sqlite3_bind_int64(rows, 2, entry.dataKey)
            let status = sqlite3_step(rows)
            guard status == SQLITE_ROW || status == SQLITE_DONE else { throw PasteLibraryReader.ReadError.unreadable }
            guard status == SQLITE_ROW else {
                undecodable += 1
                continue
            }
            // Unarchiving makes Foundation objects that are only released when an autorelease pool drains, and a loop
            // inside one task never drains the task's own: a pool per clip keeps the peak to one group.
            let external = externalFolder
            let decoded = autoreleasepool { () -> [PasteImportRecord.Representation]? in
                guard let blob = PasteLibraryReader.blob(rows, 2) else { return nil }
                guard blob.first == PasteExternalPayload.externalMarker else {
                    return blob.count > 1 ? layout.representations(in: Data(blob.dropFirst())) : nil
                }
                guard let content = PasteExternalPayload.read(
                    PasteExternalPayload.fileName(in: blob), in: external, limit: PasteLibraryReader.maxRecordBytes
                ) else { return nil }
                return layout.representations(in: content)
            }
            guard let representations = decoded else {
                undecodable += 1
                continue
            }
            var record = PasteImportRecord(
                pinboard: entry.pinboard,
                title: ClipboardAppLibraryReader.title(rows, 0),
                timestamp: entry.timestamp,
                sourceBundleID: ClipboardAppLibraryReader.text(rows, 1),
                representations: representations
            )
            record.isPinboardLocked = entry.pinboardIsLocked
            bytes += record.payloadBytes
            records.append(record)
        }
        return ImportBatch(records: records, undecodable: undecodable, read: read, bytes: bytes)
    }

    private static func rows(
        in db: OpaquePointer, sql: String, externalFolder: URL?, _ body: (PasteImportPlanner.Row) -> Void
    ) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let rows = statement else {
            throw PasteLibraryReader.ReadError.notAPasteLibrary
        }
        defer { sqlite3_finalize(rows) }
        var status = sqlite3_step(rows)
        while status == SQLITE_ROW {
            let hasData = sqlite3_column_type(rows, 1) != SQLITE_NULL
            let hasLength = sqlite3_column_type(rows, 2) != SQLITE_NULL
            var bytes = hasLength ? Int(sqlite3_column_int64(rows, 2)) : nil
            var externalFileIsUnusable = false
            if let reference = PasteLibraryReader.blob(rows, 5) {
                switch PasteExternalPayload.size(of: PasteExternalPayload.fileName(in: reference), in: externalFolder) {
                case let .bytes(size): bytes = size
                case .unusable: (bytes, externalFileIsUnusable) = (nil, true)
                }
            }
            var row = PasteImportPlanner.Row(
                snippetKey: sqlite3_column_int64(rows, 0),
                dataKey: hasData ? sqlite3_column_int64(rows, 1) : nil,
                bytes: bytes,
                timestamp: Date(timeIntervalSinceReferenceDate: sqlite3_column_double(rows, 3)),
                pinboard: ClipboardAppLibraryReader.name(rows, 4) ?? "Imported from Paste",
                externalFileIsUnusable: externalFileIsUnusable,
                pinboardIsLocked: sqlite3_column_int(rows, 6) != 0
            )
            row.isSample = sqlite3_column_int(rows, 7) != 0
            body(row)
            status = sqlite3_step(rows)
        }
        // The loop also ends on an error (a damaged page, a busy file), and a library that is merely short must not be
        // reported as the whole library.
        guard status == SQLITE_DONE else { throw PasteLibraryReader.ReadError.unreadable }
    }

    private static func fileSize(_ url: URL, _ fileManager: FileManager) -> Int {
        ((try? fileManager.attributesOfItem(atPath: url.path))?[.size] as? Int) ?? 0
    }

    private static func requireSpace(for bytes: Int, in directory: URL) throws {
        let key = URLResourceKey.volumeAvailableCapacityForImportantUsageKey
        guard let free = (try? directory.resourceValues(forKeys: [key]))?
            .volumeAvailableCapacityForImportantUsage else { return }
        if free < Int64(bytes) + 100_000_000 { throw PasteLibraryReader.ReadError.notEnoughSpace }
    }

    /// A copy left behind by a Pesto that quit or crashed during an import. A day is far longer than any import.
    static func removeStaleFolders(in directory: URL, fileManager: FileManager, now: Date = .now) {
        guard let names = try? fileManager.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where name.hasPrefix(folderPrefix) {
            let url = directory.appendingPathComponent(name)
            let modified = (try? fileManager.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
            if let modified, now.timeIntervalSince(modified) > staleAfter { PestoTempFolders.remove(url) }
        }
    }
}
#endif
