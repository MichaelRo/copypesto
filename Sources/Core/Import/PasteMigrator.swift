// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
import SwiftData

/// Imports items read from the Paste app (`PasteLibraryReader`) into Pesto.
///
/// Each record is routed through `StorageService.ingest` so encryption-at-rest, sensitivity
/// masking, and type classification apply identically to live capture — the migrator never
/// writes blobs directly. The ingested item is then pinned into a Collection whose name
/// matches the source pinboard (created on first use). Import is idempotent by content hash:
/// re-running never duplicates items. See `decisions/0011-read-only-surfaces.md`.
@ModelActor
public actor PasteMigrator {
    public struct Summary: Sendable, Equatable {
        public var imported: Int
        public var skipped: Int
        /// Of `skipped`: clips Pesto already held, or that the library held twice.
        public var alreadyHere = 0
        /// Clips not read any more because what was decoded passed `ImportCap.perImport`.
        public var leftByLimits = 0
        /// False when the import added more clips than one Undo holds (`UndoPolicy.maxClipsPerEntry`).
        public var isUndoable = true

        public init(imported: Int = 0, skipped: Int = 0) {
            self.imported = imported
            self.skipped = skipped
        }
    }

    /// An import that stopped part way (the library became unreadable, a save failed). What came in stays, is one Undo
    /// like a finished import, and is counted here, so the message can say so instead of "try again".
    public struct Interrupted: Error {
        public let summary: Summary
        public let cause: any Error
    }

    struct Run {
        var summary = Summary()
        var processedHashes = Set<String>()
        var addedIDs: [UUID] = []
        var createdBoards: [PinboardSnapshot] = []
        var locks = CollectionLocks.thisDevice
    }

    /// A record from an app on the exclusion list is skipped, as it would have been when copied: the list is how a
    /// person keeps a password manager's clips out of the history, and an import must not undo it.
    public func migrate(
        records: [PasteImportRecord],
        exclusionRules: ExclusionRules = ExclusionRules(),
        undoHistory: UndoHistory? = nil
    ) async throws
    -> Summary {
        let storage = StorageService(modelContainer: modelContainer)
        var run = Run()
        do {
            for (index, record) in records.enumerated() {
                try Task.checkCancellation()
                try await process(record, exclusionRules: exclusionRules, storage: storage, run: &run)
                if (index + 1).isMultiple(of: 100) {
                    await storage.waitForBackgroundWork()
                }
            }
            await storage.waitForBackgroundWork()
        } catch {
            await storage.waitForBackgroundWork()
            let partial = finish(run, undoHistory: undoHistory)
            throw partial.imported > 0 ? Interrupted(summary: partial, cause: error) : error
        }
        return finish(run, undoHistory: undoHistory)
    }

    /// Imports the clips of `plan` from `source` one group at a time, so a Paste library of any size costs one group of
    /// memory. Between groups the work `ingest` leaves for later (judging pictures and long texts, computing search
    /// vectors) is waited for, which keeps that backlog to one group as well. Pinboards come first and history newest
    /// first, so an import cut short has already kept what matters most. The plan knows only stored sizes, so what a
    /// compressed library decodes to is counted here against the cap. The source is discarded at the end. A person's
    /// Stop
    /// comes through `isStopRequested` and not by cancelling the task, which would cut short the picture in hand.
    public func migrate(
        plan: PasteImportPlan,
        from source: any ImportRecordSource,
        includingHistory: Bool,
        exclusionRules: ExclusionRules = ExclusionRules(),
        undoHistory: UndoHistory? = nil,
        maxDecodedBytes: Int = ImportCap.perImport.maxBytes,
        locks: CollectionLocks = .thisDevice,
        progress: (@Sendable (_ done: Int, _ total: Int) async -> Void)? = nil,
        isStopRequested: @Sendable () -> Bool = { false },
        canRecordUndo: @Sendable () -> Bool = { true }
    ) async throws
        -> Summary
    {
        let storage = StorageService(modelContainer: modelContainer)
        var run = Run(locks: locks)
        let total = plan.selectedCount(includingHistory: includingHistory)
        var done = 0
        var decodedBytes = 0
        do {
            for group in plan.batches(includingHistory: includingHistory) {
                var rest = group[...]
                while !rest.isEmpty {
                    try Task.checkCancellation()
                    if done > 0, isStopRequested() { throw CancellationError() }
                    guard decodedBytes < maxDecodedBytes else {
                        run.summary.leftByLimits += rest.count
                        break
                    }
                    let batch = try await source.batch(for: rest)
                    run.summary.skipped += batch.undecodable
                    for record in batch.records {
                        try Task.checkCancellation()
                        guard !isStopRequested() else { throw CancellationError() }
                        try await process(record, exclusionRules: exclusionRules, storage: storage, run: &run)
                    }
                    await storage.waitForBackgroundWork()
                    decodedBytes += batch.bytes
                    done += batch.read
                    rest = rest.dropFirst(max(batch.read, 1))
                    await progress?(done, total)
                }
            }
        } catch {
            await storage.waitForBackgroundWork()
            await source.discard()
            let partial = finish(run, undoHistory: undoHistory, canRecordUndo: canRecordUndo)
            throw partial.imported > 0 ? Interrupted(summary: partial, cause: error) : error
        }
        await source.discard()
        return finish(run, undoHistory: undoHistory, canRecordUndo: canRecordUndo)
    }

    func finish(_ run: Run, undoHistory: UndoHistory?, canRecordUndo: () -> Bool = { true }) -> Summary {
        var summary = run.summary
        let changed = !run.addedIDs.isEmpty || !run.createdBoards.isEmpty
        if run.addedIDs.count > UndoPolicy.maxClipsPerEntry { summary.isUndoable = false }
        if let undoHistory, canRecordUndo(), changed, run.addedIDs.count <= UndoPolicy.maxClipsPerEntry {
            let added = AddedClips(kind: .imported, ids: run.addedIDs, boards: run.createdBoards)
            undoHistory.record(UndoEntry(.clipsAdded(added)))
        }
        return summary
    }

    /// One record through `StorageService.ingest`. A text over the size Pesto keeps is counted as left out like any
    /// other record that cannot come in, so one huge clip does not end a run of thousands.
    func process(
        _ record: PasteImportRecord,
        exclusionRules: ExclusionRules,
        storage: StorageService,
        run: inout Run
    ) async throws {
        guard !Self.isMarkedConcealed(record),
              !(record.sourceBundleID.map { exclusionRules.isExcluded($0) } ?? false) else
        {
            run.summary.skipped += 1
            return
        }
        let flattened = await Self.flattenedRichText(of: record)
        guard let capture = Self.makeCapture(from: record, flattenedRichText: flattened),
              !Self.isTooLarge(capture) else
        {
            run.summary.skipped += 1
            return
        }
        // Collapse exact-duplicate content within a single run so `imported` reflects
        // distinct items, not raw record count.
        guard run.processedHashes.insert(capture.contentHash).inserted else {
            run.summary.skipped += 1
            run.summary.alreadyHere += 1
            return
        }

        let key = try BlobEncryption().loadOrCreateKey()
        let forms = ContentHash.candidates(for: capture.contentHash, key: key)
        let descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { forms.contains($0.contentHash) })
        let alreadyThere = try !modelContext.fetch(descriptor).isEmpty
        if alreadyThere {
            run.summary.skipped += 1
            run.summary.alreadyHere += 1
            return
        }
        let boardID: UUID? = if let pinboardName = record.pinboard {
            try collectionID(forPinboardNamed: pinboardName, isLocked: record.isPinboardLocked, run: &run)
        } else {
            nil
        }
        do {
            // In its collection from the first save on: a clip of a locked one is never in the open history.
            try await storage.ingest(capture, bumpsExistingDuplicate: false, collectionID: boardID)
        } catch is ClipSizePolicy.TooLarge {
            run.summary.skipped += 1
            return
        }

        // `ingest` stores nothing when Pesto holds a picture that looks the same.
        guard let item = try modelContext.fetch(descriptor).first else {
            run.summary.skipped += 1
            run.summary.alreadyHere += 1
            return
        }
        if boardID == nil, record.title == FirstRunSamples.snippetTitle {
            item.isPinned = true
        }
        if let title = record.title, !title.isEmpty, item.customTitle == nil {
            item.customTitle = title
        }
        try modelContext.saveOrRollback()
        run.summary.imported += 1
        run.addedIDs.append(item.id)
    }

    private static func isTooLarge(_ capture: PasteboardCapture) -> Bool {
        ClipSizePolicy.isTooLarge(byteCount: capture.payload.count, typeIdentifier: capture.typeIdentifier)
    }

    /// The old app kept every flavour of a copy, markers included. One that said "concealed" or "transient" is dropped
    /// as the live watcher drops it (invariant 6), so an import cannot bring back a password the app never stored.
    static func isMarkedConcealed(_ record: PasteImportRecord) -> Bool {
        record.representations.contains { ExclusionRules.concealedTypeMarkers.contains($0.uti) }
    }

    /// The plain text of a record whose best representation is rich text and which has no plain-text copy. AppKit's
    /// rich-text import runs on the main actor, so it is read here, before `makeCapture`.
    static func flattenedRichText(of record: PasteImportRecord) async -> String? {
        let types = record.representations.map { NSPasteboard.PasteboardType($0.uti) }
        guard let selected = PasteboardTypeDetector.detect(types: types), selected == .rtf || selected == .rtfd,
              plainText(in: record) == nil,
              let base64 = record.representations.first(where: { $0.uti == selected.rawValue })?.dataBase64,
              base64.utf8.count / 4 * 3 <= PasteboardWatcher.maxRichTextBytes,
              let data = Data(base64Encoded: base64) else { return nil }
        return await RichTextFlattener.plainText(from: data, type: selected)
    }

    private static func plainText(in record: PasteImportRecord) -> String? {
        let plain = record.representations.first { $0.uti == NSPasteboard.PasteboardType.string.rawValue }
        guard let base64 = plain?.dataBase64, let data = Data(base64Encoded: base64),
              let text = String(data: data, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    /// Builds a `PasteboardCapture` from a record's representations, selecting the primary
    /// type with the same priority order the live watcher uses. Rich text becomes its plain string, like a live
    /// copy (a stored RTF blob would be neither classified nor previewed). Returns nil when no supported
    /// representation is present or the record holds no text.
    static func makeCapture(from record: PasteImportRecord, flattenedRichText: String? = nil) -> PasteboardCapture? {
        let dataByType = Dictionary(
            record.representations.map { ($0.uti, $0.dataBase64) },
            uniquingKeysWith: { first, _ in first }
        )
        let types = record.representations.map { NSPasteboard.PasteboardType($0.uti) }
        guard let detected = PasteboardTypeDetector.detect(types: types) else { return nil }

        let selected: NSPasteboard.PasteboardType
        let payload: Data
        let payloadString: String?
        if detected == .rtf || detected == .rtfd {
            guard let text = plainText(in: record) ?? flattenedRichText?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !text.isEmpty else { return nil }
            selected = .string
            payload = Data(text.utf8)
            payloadString = text
        } else {
            guard let base64 = dataByType[detected.rawValue],
                  let data = Data(base64Encoded: base64), !data.isEmpty else { return nil }
            let stringTypes: Set<NSPasteboard.PasteboardType> = [.string, .URL, .fileURL]
            selected = detected
            payload = data
            payloadString = stringTypes.contains(detected) ? String(data: data, encoding: .utf8) : nil
        }
        let hash = payload.sha256Hex

        return PasteboardCapture(
            typeIdentifier: selected.rawValue,
            payload: payload,
            payloadString: payloadString,
            frontmostBundleID: record.sourceBundleID,
            timestamp: min(record.timestamp, .now),
            contentHash: hash,
            richPayload: selected == .string ? richPayload(of: record) : nil
        )
    }

    /// The formatted flavours of a text record, with the live capture's size limit, so a pasted clip keeps its bold
    /// and links.
    private static func richPayload(of record: PasteImportRecord) -> RichTextPayload? {
        func flavour(_ type: NSPasteboard.PasteboardType) -> Data? {
            guard let base64 = record.representations.first(where: { $0.uti == type.rawValue })?.dataBase64,
                  let data = Data(base64Encoded: base64), !data.isEmpty,
                  data.count <= PasteboardWatcher.maxRichTextBytes else { return nil }
            return data
        }
        let payload = RichTextPayload(rtf: flavour(.rtf), rtfd: flavour(.rtfd), html: flavour(.html))
        return payload.isEmpty ? nil : payload
    }

    /// The collection a pinboard's clips go into: the person's own of that name, or a new one. A locked pinboard never
    /// lands in an open collection: it gets a locked one of its own, locked before the first clip is in it.
    private func collectionID(forPinboardNamed name: String, isLocked: Bool, run: inout Run) throws -> UUID {
        let descriptor = FetchDescriptor<Pinboard>(predicate: #Predicate { $0.name == name })
        let locked = run.locks.current()
        let sameName = try modelContext.fetch(descriptor).filter(CollectionTargets.accepts)
        let madeNow = Set(run.createdBoards.map(\.id))
        let match = isLocked
            ? sameName.first { locked.contains($0.id) }
            : sameName.first { !locked.contains($0.id) } ?? sameName.first { !madeNow.contains($0.id) }
        if let match { return match.id }

        let style = Self.style(for: name)
        let maxOrder = try modelContext.fetch(FetchDescriptor<Pinboard>()).map(\.sortOrder).max() ?? -1
        let pinboard = Pinboard(
            name: name,
            symbolName: style.symbol,
            colorHex: style.color,
            sortOrder: maxOrder + 1
        )
        if isLocked { run.locks.lock(pinboard.id) }
        modelContext.insert(pinboard)
        try modelContext.saveOrRollback()
        run.createdBoards.append(PinboardSnapshot(pinboard))
        return pinboard.id
    }

    /// Maps Paste's default pinboard names onto sensible Pesto collection styling. Unknown
    /// names fall back to a neutral tray icon.
    private static func style(for name: String) -> (symbol: String, color: String) {
        switch name {
        case "Useful Links": ("link", "#4C8DFF")
        case "Useful Info": ("info.circle", "#34C759")
        case "Commands": ("terminal", "#AF52DE")
        case "Snippets": ("curlybraces", "#34C759")
        case "Prompts": ("text.bubble", "#FF9F0A")
        default: ("tray.full", "#8E8E93")
        }
    }
}
#endif
