// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// Which clips the widget snapshot holds (ADR 0023): the newest clips, the newest pinned ones and the clips of
/// the first collections, of any kind that `ShortcutClipSearch.isOfferedOutsidePesto` allows, within
/// `WidgetSnapshotPolicy`, each reduced to what a widget draws and, for a short text, its whole text for an in-place
/// copy.
public enum WidgetSnapshotSelection {
    /// How a clip's parts are read: asked only of clips that may be shown, and a thumbnail or a whole text only while
    /// the snapshot has room for it.
    public struct Reader {
        public var source: (ClipboardItem) -> String?
        public var thumbnail: (ClipboardItem) -> Data?
        public var fullText: (ClipboardItem) -> String?
        public var recognizedText: (ClipboardItem) -> String?
        public var sourceApp: (ClipboardItem) -> SourceAppLook
        public var isAnimated: (ClipboardItem) -> Bool
        /// Collections locked on this device (ADR 0003), whose clips are never shown.
        public var lockedCollections: Set<UUID> = []

        public init(
            source: @escaping (ClipboardItem) -> String?, thumbnail: @escaping (ClipboardItem) -> Data? = { _ in nil },
            fullText: @escaping (ClipboardItem) -> String? = { _ in nil },
            recognizedText: @escaping (ClipboardItem) -> String? = { _ in nil },
            sourceApp: @escaping (ClipboardItem) -> SourceAppLook = { $0.sourceAppLook },
            isAnimated: @escaping (ClipboardItem) -> Bool = {
                $0.type == .image
                    && ($0.blob?.mimeType == "com.compuserve.gif" || $0.blob?.mimeType == "public.gif")
            }
        ) {
            self.source = source
            self.thumbnail = thumbnail
            self.fullText = fullText
            self.recognizedText = recognizedText
            self.sourceApp = sourceApp
            self.isAnimated = isAnimated
        }
    }

    /// A collection and the clips it lists, in its order, before eligibility and the bounds are applied.
    public struct Members {
        public let collection: WidgetCollection
        public let items: [ClipboardItem]

        public init(collection: WidgetCollection, items: [ClipboardItem]) {
            self.collection = collection
            self.items = items
        }
    }

    public struct Lists {
        public let clips: [WidgetClip]
        public let pinned: [WidgetClip]
        public let collections: [WidgetCollection]
        public let collectionClipIDs: [UUID: [UUID]]
        public let collectionClips: [WidgetClip]
        public let thumbnails: [UUID: Data]
    }

    fileprivate struct Budget {
        var thumbnails = WidgetSnapshotPolicy.maxThumbnailTotalBytes
        var fullTexts = WidgetSnapshotPolicy.maxFullTextTotalBytes
        var thumbnailData: [UUID: Data] = [:]
    }

    private static let copyableKinds: Set<ClipboardType> = [.text, .code, .url, .color]

    /// Async entry point that routes uncached picture thumbnails through `MediaDecoding.current` (sandboxed
    /// `PestoImageDecoder.xpc` on macOS) one image at a time without holding a `ModelContext` across awaits.
    public static func snapshotAsync(
        in container: ModelContainer, now: Date, theme: WidgetSnapshot.Theme, previous: WidgetSnapshot? = nil,
        recognizedTexts: RecognizedTextStore = RecognizedTextStore(),
        sourceApp: @escaping @Sendable (ClipboardItem) -> SourceAppLook = { $0.sourceAppLook },
        lockedCollections: Set<UUID>,
        decoder: (any MediaDecodeBackend)? = nil,
        source: @escaping @Sendable (ClipboardItem) -> String?
    ) async throws
        -> WidgetSnapshot
    {
        let inputs = AsyncSnapshotInputs(
            now: now, theme: theme, previous: previous, recognizedTexts: recognizedTexts,
            sourceApp: sourceApp, lockedCollections: lockedCollections, source: source
        )
        let plan = try prepareAsyncSnapshot(in: container, inputs: inputs)
        guard !plan.uncachedImageIDs.isEmpty, plan.remainingThumbnailBudget > 0 else { return plan.snapshot }
        let mediaDecoder = decoder ?? MediaDecoding.current
        var remaining = plan.remainingThumbnailBudget
        var decoded: [UUID: Data] = [:]
        for id in plan.uncachedImageIDs where remaining > 0 {
            if Task.isCancelled { break }
            guard let payload = fetchImagePayload(id: id, in: container, lockedCollections: lockedCollections) else {
                continue
            }
            guard let thumb = await mediaDecoder.snapshotThumbnail(
                from: payload.data,
                maxPixel: WidgetSnapshotPolicy.thumbnailMaxPixel,
                maxBytes: WidgetSnapshotPolicy.maxThumbnailBytes,
                keepsTransparency: payload.keepsTransparency
            ), thumb.count <= WidgetSnapshotPolicy.maxThumbnailBytes, thumb.count <= remaining else { continue }
            decoded[id] = thumb
            remaining -= thumb.count
        }
        return plan.snapshot.attachingThumbnails(decoded)
    }

    private struct AsyncSnapshotInputs {
        let now: Date
        let theme: WidgetSnapshot.Theme
        let previous: WidgetSnapshot?
        let recognizedTexts: RecognizedTextStore
        let sourceApp: (ClipboardItem) -> SourceAppLook
        let lockedCollections: Set<UUID>
        let source: (ClipboardItem) -> String?
    }

    private struct AsyncSnapshotPlan {
        let snapshot: WidgetSnapshot
        let uncachedImageIDs: [UUID]
        let remainingThumbnailBudget: Int
    }

    private static func prepareAsyncSnapshot(
        in container: ModelContainer, inputs: AsyncSnapshotInputs
    ) throws
        -> AsyncSnapshotPlan
    {
        try StoreMutationGate.withReadLock(for: container) {
            try autoreleasepool {
                let context = ModelContext(container)
                let kept = inputs.previous?.allThumbnails ?? [:]
                let keptAnimated = Dictionary(
                    (inputs.previous?.allClips ?? []).map { ($0.id, $0.isAnimated) },
                    uniquingKeysWith: { first, _ in first }
                )
                var uncached: [UUID] = []
                var seenUncached: Set<UUID> = []
                let reader = Reader(
                    source: inputs.source,
                    thumbnail: { item in
                        if let cached = kept[item.id] { return cached }
                        if seenUncached.insert(item.id).inserted { uncached.append(item.id) }
                        return nil
                    },
                    fullText: { item in
                        item.byteSize <= WidgetSnapshotPolicy.maxFullTextBytes ? item.blob?.decryptedText() : nil
                    },
                    recognizedText: { item in
                        item.type == .image && inputs.recognizedTexts.exists(for: item.id)
                            ? inputs.recognizedTexts.load(for: item.id)
                            : nil
                    },
                    sourceApp: inputs.sourceApp,
                    isAnimated: { item in
                        guard item.type == .image else { return false }
                        if let cached = keptAnimated[item.id] { return cached }
                        return item.blob?.mimeType == "com.compuserve.gif" || item.blob?.mimeType == "public.gif"
                    }
                )
                let base = try snapshot(
                    in: context,
                    now: inputs.now,
                    theme: inputs.theme,
                    reader: reader,
                    lockedCollections: inputs.lockedCollections
                )
                let usedBytes = base.thumbnails.values.reduce(0) { $0 + $1.count }
                return AsyncSnapshotPlan(
                    snapshot: base,
                    uncachedImageIDs: uncached,
                    remainingThumbnailBudget: max(0, WidgetSnapshotPolicy.maxThumbnailTotalBytes - usedBytes)
                )
            }
        }
    }

    private struct SealedImageDTO {
        let ciphertext: Data
        let nonce: Data
        let aad: Data?
        let keepsTransparency: Bool
    }

    private static func fetchImagePayload(
        id: UUID,
        in container: ModelContainer,
        lockedCollections: Set<UUID>
    )
    -> (data: Data, keepsTransparency: Bool)? {
        let dto: SealedImageDTO? = StoreMutationGate.withReadLock(for: container) {
            autoreleasepool { () -> SealedImageDTO? in
                let context = ModelContext(container)
                var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
                descriptor.fetchLimit = 1
                descriptor.relationshipKeyPathsForPrefetching = [\.blob]
                guard let item = (try? context.fetch(descriptor))?.first,
                      isEligible(item, locked: lockedCollections),
                      let blob = item.blob else { return nil }
                return SealedImageDTO(
                    ciphertext: StoreMutationGate.copyDetached(blob.encryptedData),
                    nonce: StoreMutationGate.copyDetached(blob.nonceData),
                    aad: blob.associatedData,
                    keepsTransparency: item.metadata.pictureSignals?.hasTransparency == true
                )
            }
        }
        guard let dto else { return nil }
        let envelope = BlobEncryption.EncryptedEnvelope(ciphertext: dto.ciphertext, nonce: dto.nonce)
        guard let data = try? BlobEncryption().decrypt(envelope, associatedData: dto.aad) else { return nil }
        return (data, dto.keepsTransparency)
    }

    /// `previous` lends its thumbnails to the same clips, so a rewrite decodes only pictures that are new to it. Reads
    /// with the given context, so it runs wherever that context belongs.
    public static func snapshot(
        in context: ModelContext, now: Date, theme: WidgetSnapshot.Theme, previous: WidgetSnapshot? = nil,
        recognizedTexts: RecognizedTextStore = RecognizedTextStore(),
        sourceApp: @escaping (ClipboardItem) -> SourceAppLook = { $0.sourceAppLook },
        lockedCollections: Set<UUID>,
        source: @escaping (ClipboardItem) -> String?
    ) throws
        -> WidgetSnapshot
    {
        let kept = previous?.allThumbnails ?? [:]
        let keptAnimated = Dictionary(
            (previous?.allClips ?? []).map { ($0.id, $0.isAnimated) },
            uniquingKeysWith: { first, _ in first }
        )
        let reader = Reader(
            source: source,
            thumbnail: { item in
                kept[item.id] ?? item.blob?.decryptedData().flatMap {
                    ImageDownsampler.snapshotThumbnail(
                        from: $0, maxPixel: WidgetSnapshotPolicy.thumbnailMaxPixel,
                        maxBytes: WidgetSnapshotPolicy.maxThumbnailBytes,
                        keepsTransparency: item.metadata.pictureSignals?.hasTransparency == true
                    )
                }
            },
            fullText: { item in
                item.byteSize <= WidgetSnapshotPolicy.maxFullTextBytes ? item.blob?.decryptedText() : nil
            },
            recognizedText: { item in
                item.type == .image && recognizedTexts.exists(for: item.id) ? recognizedTexts.load(for: item.id) : nil
            },
            sourceApp: sourceApp,
            isAnimated: { item in
                guard item.type == .image else { return false }
                if let cached = keptAnimated[item.id] { return cached }
                return item.blob?.mimeType == "com.compuserve.gif" || item.blob?.mimeType == "public.gif"
            }
        )
        return try snapshot(in: context, now: now, theme: theme, reader: reader, lockedCollections: lockedCollections)
    }

    public static func snapshot(
        in context: ModelContext, now: Date, theme: WidgetSnapshot.Theme, reader: Reader,
        lockedCollections: Set<UUID>
    ) throws
    -> WidgetSnapshot {
        var reader = reader
        reader.lockedCollections = lockedCollections
        var newest = FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        newest.fetchLimit = WidgetSnapshotPolicy.scanLimit
        newest.relationshipKeyPathsForPrefetching = [\.blob]
        let lists = try lists(
            newest: context.fetch(newest),
            pinned: newestPinned(in: context, locked: lockedCollections, limit: WidgetSnapshotPolicy.scanLimit),
            collections: members(
                in: context,
                locked: lockedCollections
            ),
            reader: reader
        )
        return WidgetSnapshot(
            createdAt: now, theme: theme, clips: lists.clips, pinned: lists.pinned, collections: lists.collections,
            collectionClipIDs: lists.collectionClipIDs, collectionClips: lists.collectionClips,
            thumbnails: lists.thumbnails
        )
    }

    /// The newest pinned clips outside the locked collections. It reads further while locked ones take the places, by a
    /// growing limit: SwiftData does not apply a fetch offset to clips that are not saved yet.
    public static func newestPinned(in context: ModelContext, locked: Set<UUID>, limit: Int) throws
        -> [ClipboardItem]
    {
        var newest = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.isPinned },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        newest.relationshipKeyPathsForPrefetching = [\.blob]
        var reach = max(limit, 1)
        while true {
            newest.fetchLimit = reach
            let clips = try context.fetch(newest)
            let open = clips.filter { clip in clip.collectionID.map { !locked.contains($0) } ?? true }
            if open.count >= limit || clips.count < reach { return Array(open.prefix(limit)) }
            reach *= 4
        }
    }

    /// The first collections by `sortOrder` (as Pesto's own lists sort them), each with the clips that may be shown, in
    /// its order: a plain collection's newest `collectionScanLimit` members as `CollectionOrder` lists them, a smart
    /// one's matches among the newest `smartScanLimit` clips, newest first.
    public static func members(in context: ModelContext, locked: Set<UUID> = []) throws -> [Members] {
        let boards = FetchDescriptor<Pinboard>(sortBy: [SortDescriptor(\.sortOrder)])
        let collections = try Array(
            context.fetch(boards).filter { !locked.contains($0.id) }
                .prefix(WidgetSnapshotPolicy.maxCollections)
        )
        let plainIDs = Set(collections.filter { !$0.isSmart }.map(\.id))
        let plainWindows = try fetchPlainCollectionWindows(plainIDs: plainIDs, in: context, locked: locked)
        var smartWindow: [ClipboardItem]?
        var members: [Members] = []
        members.reserveCapacity(collections.count)
        for board in collections {
            let items: [ClipboardItem]
            if board.isSmart {
                if smartWindow == nil {
                    var newest = FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
                    newest.fetchLimit = WidgetSnapshotPolicy.smartScanLimit
                    newest.relationshipKeyPathsForPrefetching = [\.blob]
                    smartWindow = try context.fetch(newest)
                }
                items = smartMatches(
                    of: board, in: smartWindow ?? [], limit: WidgetSnapshotPolicy.maxClips, locked: locked
                )
            } else {
                let window = plainWindows[board.id] ?? []
                items = CollectionOrder.top(WidgetSnapshotPolicy.maxClips, of: window, prewarmed: true)
            }
            members.append(Members(collection: widgetCollection(board), items: items))
        }
        return members
    }

    private static func fetchPlainCollectionWindows(
        plainIDs: Set<UUID>,
        in context: ModelContext,
        locked: Set<UUID>
    ) throws
    -> [UUID: [ClipboardItem]] {
        guard !plainIDs.isEmpty else { return [:] }
        let limit = WidgetSnapshotPolicy.collectionScanLimit
        var windows: [UUID: [ClipboardItem]] = [:]
        windows.reserveCapacity(plainIDs.count)
        var toWarm: [ClipboardItem] = []
        toWarm.reserveCapacity(plainIDs.count * limit)
        for boardID in plainIDs {
            let eligible = try fetchSingleCollectionWindow(boardID: boardID, limit: limit, in: context, locked: locked)
            windows[boardID] = eligible
            toWarm.append(contentsOf: eligible)
        }
        CollectionOrder.warmMetadata(for: toWarm)
        return windows
    }

    private static func fetchSingleCollectionWindow(
        boardID: UUID, limit: Int, in context: ModelContext, locked: Set<UUID>
    ) throws
    -> [ClipboardItem] {
        var newest = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.collectionID == boardID },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        newest.fetchLimit = limit
        newest.relationshipKeyPathsForPrefetching = [\.blob]
        return try context.fetch(newest).filter { isEligible($0, locked: locked) }
    }

    /// The lists come newest first and each collection in its own order. The newest clips are chosen first, then the
    /// pinned ones, then the collections', so they claim the room for thumbnails and whole texts in that order; a
    /// clip already chosen is reused rather than read twice.
    public static func lists(
        newest: [ClipboardItem], pinned: [ClipboardItem], collections: [Members] = [], reader: Reader
    )
    -> Lists {
        var budget = Budget()
        let clips = choose(from: newest, limit: WidgetSnapshotPolicy.maxClips, reader: reader, budget: &budget)
        var chosen = Dictionary(clips.map { ($0.id, $0) }) { first, _ in first }
        var pins: [WidgetClip] = []
        for item in pinned where pins.count < WidgetSnapshotPolicy.maxPinned
            && item.isPinned
            && (chosen[item.id] != nil || mayInclude(item, reader: reader))
        {
            if let known = chosen[item.id] {
                pins.append(known)
            } else {
                let made = clip(for: item, reader: reader, budget: &budget)
                chosen[item.id] = made
                pins.append(made)
            }
        }
        var ids: [UUID: [UUID]] = [:]
        var extra: [WidgetClip] = []
        for members in collections.prefix(WidgetSnapshotPolicy.maxCollections) {
            var listed: [UUID] = []
            for item in members.items where listed.count < WidgetSnapshotPolicy.maxClips
                && (chosen[item.id] != nil || mayInclude(item, reader: reader))
            {
                guard !listed.contains(item.id) else { continue }
                if chosen[item.id] == nil {
                    let made = clip(for: item, reader: reader, budget: &budget)
                    chosen[item.id] = made
                    extra.append(made)
                }
                listed.append(item.id)
            }
            ids[members.collection.id] = listed
        }
        return Lists(
            clips: clips, pinned: pins, collections: collections.prefix(WidgetSnapshotPolicy.maxCollections)
                .map(\.collection), collectionClipIDs: ids, collectionClips: extra, thumbnails: budget.thumbnailData
        )
    }

    /// The newest clips only, as `lists` chooses them (with thumbnails attached on each clip for callers without a
    /// `WidgetSnapshot` wrapper).
    public static func clips(from newest: [ClipboardItem], reader: Reader) -> [WidgetClip] {
        let result = lists(newest: newest, pinned: [], reader: reader)
        return result.clips.map { clip in
            result.thumbnails[clip.id].map { clip.withThumbnail($0) } ?? clip
        }
    }

    public static func isEligible(_ item: ClipboardItem, locked: Set<UUID>) -> Bool {
        ShortcutClipSearch.isOfferedOutsidePesto(item, locked: locked)
    }

    /// A smart collection whose rules do not decode or compile shows nothing, as it does in Pesto.
    static func smartMatches(
        of board: Pinboard, in window: [ClipboardItem], limit: Int, locked: Set<UUID>
    )
    -> [ClipboardItem] {
        guard let rules = board.compiledRuleSet else { return [] }
        var matches: [ClipboardItem] = []
        for item in window where matches.count < limit && isEligible(item, locked: locked) {
            if rules.matches(item) { matches.append(item) }
        }
        return matches
    }
}

private extension WidgetSnapshotSelection {
    static func mayInclude(_ item: ClipboardItem, reader: Reader) -> Bool {
        guard isEligible(item, locked: reader.lockedCollections) else { return false }
        guard item.type == .image else { return true }
        if SensitiveContentDetector.detectAnywhere(in: item.displayPreviewText) != nil {
            return false
        }
        if let ocr = reader.recognizedText(item), SensitiveContentDetector.detectAnywhere(in: ocr) != nil {
            return false
        }
        return true
    }

    static func widgetCollection(_ board: Pinboard) -> WidgetCollection {
        WidgetCollection(
            id: board.id, name: cut(board.name, WidgetSnapshotPolicy.maxCollectionNameCharacters),
            symbolName: cut(board.symbolName, WidgetSnapshotPolicy.maxSymbolNameCharacters),
            colorHex: cut(board.colorHex, 7), isSmart: board.isSmart
        )
    }

    static func choose(from items: [ClipboardItem], limit: Int, reader: Reader, budget: inout Budget)
    -> [WidgetClip] {
        var chosen: [WidgetClip] = []
        for item in items where chosen.count < limit && mayInclude(item, reader: reader) {
            chosen.append(clip(for: item, reader: reader, budget: &budget))
        }
        return chosen
    }

    static func clip(for item: ClipboardItem, reader: Reader, budget: inout Budget) -> WidgetClip {
        if item.type == .image, budget.thumbnails > 0, budget.thumbnailData[item.id] == nil,
           let made = reader.thumbnail(item),
           made.count <= WidgetSnapshotPolicy.maxThumbnailBytes, made.count <= budget.thumbnails
        {
            budget.thumbnailData[item.id] = made
            budget.thumbnails -= made.count
        }
        var whole: String?
        if copyableKinds.contains(item.type), budget.fullTexts > 0, let text = reader.fullText(item), !text.isEmpty,
           text.utf8.count <= WidgetSnapshotPolicy.maxFullTextBytes, text.utf8.count <= budget.fullTexts
        {
            whole = text
            budget.fullTexts -= text.utf8.count
        }
        let preview = item.displayPreviewText
        let link = item.type == .url ? LinkDisplay.parse(preview) : nil
        let fileURLs = item.type == .file ? FileClip.urls(from: preview) : []
        let shown: String = if item.type == .file {
            if !fileURLs.isEmpty {
                FileClip.summary(of: preview).title
            } else {
                DisplayTextSanitizer.stripBidiOverrides(URL(fileURLWithPath: preview).lastPathComponent)
            }
        } else {
            preview
        }
        let fileExt: String? = item.type == .file ? {
            guard fileURLs.count == 1, let first = fileURLs.first, !first.hasDirectoryPath else { return nil }
            return FileClip.canonicalExtensionLabel(for: first.pathExtension)
        }() : nil
        let colorHexValue = colorHex(of: item, preview: preview)
        let colorLitValue: String? = colorHexValue != nil
            ? cut(preview.trimmingCharacters(in: .whitespacesAndNewlines), ColorPreviewPolicy.maximumLength) : nil
        let boundedLanguage: String? = item.type == .code
            ? item.detectedLanguage.map { cut($0, 24) }.flatMap { $0.isEmpty ? nil : $0 } : nil
        let boundedHint: EntityCardSpecimen? = item.type == .text && item.sensitivityRaw == nil
            ? item.metadata.entityHint?.boundedForExport() : nil
        let look = reader.sourceApp(item)
        return WidgetClip(
            id: item.id, kind: item.type, text: cut(shown, WidgetSnapshotPolicy.maxPreviewCharacters),
            fullText: whole,
            linkHost: link.map { cut($0.host, WidgetSnapshotPolicy.maxLinkPartCharacters) },
            linkPath: link.flatMap { $0.rest.isEmpty ? nil : cut($0.rest, WidgetSnapshotPolicy.maxLinkPartCharacters) },
            colorHex: colorHexValue,
            colorLiteral: colorLitValue,
            source: reader.source(item)
                .flatMap { $0.isEmpty ? nil : cut($0, WidgetSnapshotPolicy.maxSourceCharacters) },
            date: item.timestamp, isPinned: item.isPinned, thumbnail: nil,
            sourceBundleID: look.bundleID, sourceColorHex: look.colorHex,
            pictureSignals: item.type == .image ? item.metadata.pictureSignals : nil,
            detectedLanguage: boundedLanguage,
            isAnimated: item.type == .image && reader.isAnimated(item),
            fileSymbol: item.type == .file ? FileClip.symbolName(forText: preview) : nil,
            fileExtension: fileExt,
            entityHint: boundedHint
        )
    }

    /// A color clip's swatch: its stored preview is the color's text, the one preview kept in the clear (ADR 0002).
    static func colorHex(of item: ClipboardItem, preview: String) -> String? {
        switch item.type {
        case .color: ColorPreviewPolicy.mayStoreInTheClear(preview)
            ? ColorLiteralParser.color(fromWholeString: preview).map(hex)
            : nil
        default: nil
        }
    }

    static func cut(_ text: String, _ limit: Int) -> String {
        EncodedText.prefix(text, maxCharacters: limit)
    }

    static func hex(_ color: HexColorComponents) -> String {
        func byte(_ channel: Double) -> Int {
            Int((min(max(channel, 0), 1) * 255).rounded())
        }
        return String(format: "%02X%02X%02X", byte(color.red), byte(color.green), byte(color.blue))
    }
}
