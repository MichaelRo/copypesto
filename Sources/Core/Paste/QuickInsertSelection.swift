// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// Which clips the quick-insert set holds (ADR 0022): pinned clips, then snippets that need nothing from the person,
/// then the newest text, each newest first, within `QuickInsertPolicy`. Only text a field can take (text, code, a
/// link as its address, a color as its value), and only what `ShortcutClipSearch.isOfferedOutsidePesto` allows.
public enum QuickInsertSelection {
    private static let insertableTypes: Set<ClipboardType> = [.text, .code, .url, .color, .image]

    /// How a clip's parts are read: asked only of clips that may be offered, and within the set's size budget.
    public struct Reader {
        public var text: (ClipboardItem) -> String?
        public var thumbnailRevision: (ClipboardItem) -> String?
        public var recognizedText: (ClipboardItem) -> String?
        public var source: (ClipboardItem) -> (name: String?, isThisDevice: Bool)
        public var isAnimated: (ClipboardItem) -> Bool
        public var fieldMemory: (ClipboardItem) -> [String: String]?
        public var sourceApp: (ClipboardItem) -> SourceAppLook

        public init(
            text: @escaping (ClipboardItem) -> String?,
            thumbnailRevision: @escaping (ClipboardItem) -> String? = { $0.quickInsertThumbnailRevision() },
            recognizedText: @escaping (ClipboardItem) -> String? = { _ in nil },
            source: @escaping (ClipboardItem) -> (name: String?, isThisDevice: Bool) = {
                QuickInsertSelection.defaultSource(for: $0)
            },
            isAnimated: @escaping (ClipboardItem) -> Bool = {
                $0.blob?.mimeType == "com.compuserve.gif" || $0.blob?.mimeType == "public.gif"
            },
            fieldMemory: @escaping (ClipboardItem) -> [String: String]? = {
                $0.sensitivityRaw == nil ? $0.metadata.fieldMemory : nil
            },
            sourceApp: @escaping (ClipboardItem) -> SourceAppLook = { $0.sourceAppLook }
        ) {
            self.text = text
            self.thumbnailRevision = thumbnailRevision
            self.recognizedText = recognizedText
            self.source = source
            self.isAnimated = isAnimated
            self.fieldMemory = fieldMemory
            self.sourceApp = sourceApp
        }
    }

    /// Which collections the quick-insert set carries (ADR 0022).
    public enum CollectionMode: Equatable, Sendable {
        case all
        case custom([UUID])
    }

    /// What the person chose in iOS Settings for the keyboard and AutoFill (ADR 0022).
    public struct Options: Equatable, Sendable {
        public var collectionMode: CollectionMode
        public var hiddenCollectionIDs: Set<UUID>
        /// Collections locked on this device (ADR 0003): neither their chips nor their clips are carried.
        public var lockedCollectionIDs: Set<UUID>
        public var returnsAfterInsert: Bool
        public var keyboardSize: KeyboardSize
        public var accent: WidgetSnapshot.Theme
        public var keyboardEnabled: Bool
        public var autoFillEnabled: Bool
        public var rememberFillIns: Bool
        /// What the keyboard does with a copy made while it is open (ADR 0022); off unless the keyboard is on.
        public var capture: KeyboardCaptureSettings
        /// Pesto's Apple Intelligence switch, carried for the keyboard's Ask (ADR 0022).
        public var asksWithModel: Bool
        /// Mirrors `Setting.screenSharingPrivacy` so the keyboard hides during screen capture only when enabled.
        public var hidesWhileCaptured: Bool

        public var collectionIDs: [UUID] {
            if case let .custom(ids) = collectionMode { return ids }
            return []
        }

        public init(
            collectionIDs: [UUID] = [],
            collectionMode: CollectionMode? = nil,
            hiddenCollectionIDs: Set<UUID> = [],
            lockedCollectionIDs: Set<UUID> = [],
            returnsAfterInsert: Bool = true,
            keyboardSize: KeyboardSize = .system,
            accent: WidgetSnapshot.Theme = .brand,
            keyboardEnabled: Bool = true,
            autoFillEnabled: Bool = true,
            rememberFillIns: Bool = true,
            capture: KeyboardCaptureSettings = .off,
            asksWithModel: Bool = false,
            hidesWhileCaptured: Bool = false
        ) {
            self.collectionMode = collectionMode ?? .custom(collectionIDs)
            self.hiddenCollectionIDs = hiddenCollectionIDs
            self.lockedCollectionIDs = lockedCollectionIDs
            self.returnsAfterInsert = returnsAfterInsert
            self.keyboardSize = keyboardSize
            self.accent = accent
            self.keyboardEnabled = keyboardEnabled
            self.autoFillEnabled = autoFillEnabled
            self.rememberFillIns = rememberFillIns
            self.capture = capture
            self.asksWithModel = asksWithModel
            self.hidesWhileCaptured = hidesWhileCaptured
        }

        /// As the settings hold them: `Setting.keyboardCollections` is `*` for all eligible collections, or ids
        /// joined by commas; one that does not read as an id, or a repeat, is dropped.
        public init(
            storedCollections: String,
            hiddenCollectionIDs: Set<UUID> = [],
            lockedCollectionIDs: Set<UUID> = [],
            returnsAfterInsert: Bool,
            keyboardSize: KeyboardSize = .system,
            accent: WidgetSnapshot.Theme = .brand,
            keyboardEnabled: Bool = true,
            autoFillEnabled: Bool = true,
            rememberFillIns: Bool = true,
            capture: KeyboardCaptureSettings = .off,
            asksWithModel: Bool = false,
            hidesWhileCaptured: Bool = false
        ) {
            let trimmed = storedCollections.trimmingCharacters(in: .whitespacesAndNewlines)
            var seen: Set<UUID> = []
            let mode: CollectionMode = trimmed == QuickInsertPolicy.allCollectionsToken ? .all : .custom(
                trimmed.split(separator: ",").compactMap {
                    UUID(uuidString: String($0).trimmingCharacters(in: .whitespacesAndNewlines))
                }.filter { seen.insert($0).inserted }
            )
            self.init(
                collectionMode: mode, hiddenCollectionIDs: hiddenCollectionIDs,
                lockedCollectionIDs: lockedCollectionIDs, returnsAfterInsert: returnsAfterInsert,
                keyboardSize: keyboardSize, accent: accent, keyboardEnabled: keyboardEnabled,
                autoFillEnabled: autoFillEnabled, rememberFillIns: rememberFillIns, capture: capture,
                asksWithModel: asksWithModel, hidesWhileCaptured: hidesWhileCaptured
            )
        }

        /// The keyboard saves nothing while it is turned off.
        public var keyboardCapture: KeyboardCaptureSettings {
            keyboardEnabled ? capture : .off
        }

        public static func stored(_ ids: [UUID]) -> String {
            ids.map(\.uuidString).joined(separator: ",")
        }

        /// Resolves eligible collections in display order, filtering out the auto-created `Snippets` smart collection,
        /// mobile-hidden collections, and bounding to `QuickInsertPolicy.maxCollections`.
        public func resolvedCollections(from boards: [Pinboard]) -> [Pinboard] {
            let eligible: [Pinboard] = switch collectionMode {
            case .all:
                boards
                    .sorted { $0.sortOrder < $1.sortOrder }
                    .filter {
                        !$0.isSnippetsSmartCollection && !hiddenCollectionIDs.contains($0.id)
                            && !lockedCollectionIDs.contains($0.id)
                    }
            case let .custom(ids):
                ids.compactMap { id in
                    boards.first {
                        $0.id == id && !hiddenCollectionIDs.contains($0.id) && !lockedCollectionIDs.contains($0.id)
                    }
                }
            }
            return Array(eligible.prefix(QuickInsertPolicy.maxCollections))
        }
    }

    public typealias CleanTextCache = QuickInsertCleanTextCache

    /// A chosen collection and its clips in its own order.
    public struct Members {
        public let collection: Pinboard
        public let items: [ClipboardItem]
    }

    public static func set(
        in context: ModelContext, now: Date, options: Options = Options(),
        recognizedTexts: RecognizedTextStore = RecognizedTextStore(),
        source: ((ClipboardItem) -> (name: String?, isThisDevice: Bool))? = nil,
        sourceApp: @escaping (ClipboardItem) -> SourceAppLook = { $0.sourceAppLook },
        text: @escaping (ClipboardItem) -> String? = { $0.blob?.decryptedText() },
        cleanTextCache: CleanTextCache? = nil
    ) throws
        -> QuickInsertSet
    {
        let reader = Reader(
            text: text,
            recognizedText: { item in
                RecognizedText.text(of: item, store: recognizedTexts)
            },
            source: source ?? { defaultSource(for: $0) },
            sourceApp: sourceApp
        )
        return try set(in: context, now: now, options: options, reader: reader, cleanTextCache: cleanTextCache)
    }

    public static func set(
        in context: ModelContext, now: Date, options: Options = Options(), reader: Reader,
        cleanTextCache: CleanTextCache? = nil
    ) throws
        -> QuickInsertSet
    {
        let pinned = try WidgetSnapshotSelection.newestPinned(
            in: context, locked: options.lockedCollectionIDs, limit: QuickInsertPolicy.scanLimit
        )
        var recent = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { !$0.isPinned }, sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        recent.fetchLimit = QuickInsertPolicy.scanLimit
        recent.relationshipKeyPathsForPrefetching = [\.blob]
        let chosen = try members(of: options, in: context)
        let lists = try lists(
            pinned: pinned, recent: context.fetch(recent), collections: chosen, reader: reader,
            rememberFillIns: options.rememberFillIns, locked: options.lockedCollectionIDs,
            cleanTextCache: cleanTextCache
        )
        return QuickInsertSet(
            createdAt: now, entries: lists.entries, collections: lists.collections,
            returnsAfterInsert: options.returnsAfterInsert,
            accent: options.accent, keyboardSize: options.keyboardSize,
            keyboardEnabled: options.keyboardEnabled, autoFillEnabled: options.autoFillEnabled,
            capture: options.keyboardCapture, asksWithModel: options.asksWithModel,
            hidesWhileCaptured: options.hidesWhileCaptured
        )
    }

    public static func members(of options: Options, in context: ModelContext) throws -> [Members] {
        let boards = try context.fetch(FetchDescriptor<Pinboard>(sortBy: [SortDescriptor(\.sortOrder)]))
        return try members(
            ofBoards: options.resolvedCollections(from: boards), in: context, locked: options.lockedCollectionIDs
        )
    }

    /// The chosen collections that still exist, in the person's order, at most `maxCollections`: a plain one's newest
    /// members as `CollectionOrder` lists them, a smart one's matches among the newest clips.
    public static func members(of ids: [UUID], in context: ModelContext) throws -> [Members] {
        let boards = try context.fetch(FetchDescriptor<Pinboard>())
        return try members(ofBoards: Options(collectionIDs: ids).resolvedCollections(from: boards), in: context)
    }

    /// `pinned` and `recent` come newest first; `text` opens a clip's whole text, and is asked only of clips that
    /// may be offered.
    public static func entries(
        pinned: [ClipboardItem], recent: [ClipboardItem], text: (ClipboardItem) -> String?
    )
    -> [QuickInsertEntry] {
        withoutActuallyEscaping(text) { escapingText in
            lists(pinned: pinned, recent: recent, collections: [], text: escapingText).entries
        }
    }

    /// Pinned, snippets and recent clips first, then each chosen collection's: a clip already chosen is listed by the
    /// collection rather than carried twice, and all of it shares one size budget.
    public static func lists(
        pinned: [ClipboardItem], recent: [ClipboardItem], collections: [Members],
        text: @escaping (ClipboardItem) -> String?
    )
    -> (entries: [QuickInsertEntry], collections: [QuickInsertCollection]) {
        lists(pinned: pinned, recent: recent, collections: collections, reader: Reader(text: text))
    }

    public static func lists(
        pinned: [ClipboardItem], recent: [ClipboardItem], collections: [Members], reader: Reader,
        rememberFillIns: Bool = true, locked: Set<UUID> = [],
        cleanTextCache: CleanTextCache? = nil
    )
    -> (entries: [QuickInsertEntry], collections: [QuickInsertCollection]) {
        var state = SelectionBuildState(
            budget: QuickInsertPolicy.maxTotalBytes,
            extras: ExtraBudgets(),
            rememberFillIns: rememberFillIns,
            locked: locked,
            reader: reader,
            cleanTextCache: cleanTextCache
        )
        // Pins outside a collection, then recent clips, then pins a collection holds: those have a place of their own.
        state.addPins(pinned.filter { $0.collectionID == nil })
        for item in recent {
            if state.latest.count >= QuickInsertPolicy.maxRecent { break }
            guard !state.chosen.contains(item.id), let made = state.makeEntry(item, section: .recent) else { continue }
            state.chosen.insert(item.id)
            state.latest.append(made)
        }
        state.addPins(pinned.filter { $0.collectionID != nil })
        state.sortPins(like: pinned)
        var chosen = state.chosen
        let (extra, carried) = collectCollections(
            collections, chosen: &chosen, makeEntry: { state.makeEntry($0, section: .collection) }
        )
        cleanTextCache?.retain(only: chosen, keepingImages: state.inspectedImageIDs)
        return (state.pins + state.snippets + state.latest + extra, carried)
    }

    private struct SelectionBuildState {
        var budget: Int
        var extras: ExtraBudgets
        let rememberFillIns: Bool
        let locked: Set<UUID>
        let reader: Reader
        let cleanTextCache: CleanTextCache?
        var pins: [QuickInsertEntry] = []
        var inspectedImageIDs: Set<UUID> = []
        var snippets: [QuickInsertEntry] = []
        var latest: [QuickInsertEntry] = []
        var chosen: Set<UUID> = []

        mutating func addPins(_ items: [ClipboardItem]) {
            for item in items {
                if pins.count >= QuickInsertPolicy.maxPinned, snippets.count >= QuickInsertPolicy.maxSnippets { break }
                guard !chosen.contains(item.id), let made = makeEntry(item, section: .pinned) else { continue }
                chosen.insert(item.id)
                if made.section == .snippets { snippets.append(made) } else { pins.append(made) }
            }
        }

        mutating func sortPins(like items: [ClipboardItem]) {
            let place = Dictionary(items.enumerated().map { ($1.id, $0) }, uniquingKeysWith: min)
            pins.sort { place[$0.id, default: .max] < place[$1.id, default: .max] }
            snippets.sort { place[$0.id, default: .max] < place[$1.id, default: .max] }
        }

        mutating func makeEntry(_ item: ClipboardItem, section: QuickInsertEntry.Section) -> QuickInsertEntry? {
            guard QuickInsertSelection.isEligible(item, locked: locked) else { return nil }
            if item.type == .image {
                guard !QuickInsertSelection.isFullSection(
                    section, pins: pins.count, snippets: snippets.count, latest: latest.count
                ), extras.pictures < QuickInsertPolicy.maxPictures else { return nil }
                inspectedImageIDs.insert(item.id)
                return QuickInsertSelection.makeImageEntry(
                    item, section: section, reader: reader, budgets: &extras, cleanTextCache: cleanTextCache
                )
            }
            if section != .pinned {
                guard !QuickInsertSelection.isFullSection(
                    section, pins: pins.count, snippets: snippets.count, latest: latest.count
                ) else { return nil }
            } else if pins.count >= QuickInsertPolicy.maxPinned, snippets.count >= QuickInsertPolicy.maxSnippets {
                return nil
            }
            guard item.byteSize <= QuickInsertPolicy.maxEntryBytes,
                  let body = QuickInsertSelection.cleanText(
                      for: item, reader: reader, budget: budget, cache: cleanTextCache
                  ) else { return nil }
            let cost = EncodedText.bytes(body)
            let isSnippet = item.isPinned && TemplateExpander.containsPlaceholders(body)
            let targetSection: QuickInsertEntry.Section = (section == .pinned && isSnippet) ? .snippets : section
            guard !QuickInsertSelection.isFullSection(
                targetSection, pins: pins.count, snippets: snippets.count, latest: latest.count
            ), !isSnippet || TemplateExpander.fillsWithoutSystemContext(body) else { return nil }
            var remaining = budget - cost
            let memory = isSnippet
                ? QuickInsertSelection.safeFieldMemory(
                    for: item, body: body, rememberFillIns: rememberFillIns, reader: reader, budget: &remaining
                )
                : nil
            let draft = TextEntryDraft(body: body, section: targetSection, isSnippet: isSnippet, fieldMemory: memory)
            var made = QuickInsertSelection.makeTextEntry(item, draft: draft, reader: reader, includeEntityHint: true)
            if !extras.chargeMetadata(of: made) {
                guard made.entityHint != nil else { return nil }
                made = QuickInsertSelection.makeTextEntry(item, draft: draft, reader: reader, includeEntityHint: false)
                guard extras.chargeMetadata(of: made) else { return nil }
            }
            budget = remaining
            return made
        }
    }

    private static func cleanText(
        for item: ClipboardItem,
        reader: Reader,
        budget: Int,
        cache: CleanTextCache?
    )
    -> String? {
        if let cached = cache?.verifiedText(for: item) {
            guard !cached.isEmpty, cached.utf8.count <= QuickInsertPolicy.maxEntryBytes,
                  EncodedText.bytes(cached) <= budget else { return nil }
            return cached
        }
        guard let body = reader.text(item), !body.isEmpty,
              body.utf8.count <= QuickInsertPolicy.maxEntryBytes else { return nil }
        guard EncodedText.bytes(body) <= budget,
              SensitiveContentDetector.detectAnywhere(in: body) == nil else { return nil }
        cache?.store(body, for: item)
        return body
    }
}

private extension QuickInsertSelection {
    static func isFullSection(_ section: QuickInsertEntry.Section, pins: Int, snippets: Int, latest: Int) -> Bool {
        switch section {
        case .pinned: pins >= QuickInsertPolicy.maxPinned
        case .snippets: snippets >= QuickInsertPolicy.maxSnippets
        case .recent: latest >= QuickInsertPolicy.maxRecent
        case .collection: false
        }
    }

    static func collectCollections(
        _ collections: [Members],
        chosen: inout Set<UUID>,
        makeEntry: (ClipboardItem) -> QuickInsertEntry?
    )
    -> (extra: [QuickInsertEntry], carried: [QuickInsertCollection]) {
        var extra: [QuickInsertEntry] = []
        var carried: [QuickInsertCollection] = []
        for members in collections {
            var ids: [UUID] = []
            for item in members.items where ids.count < QuickInsertPolicy.maxCollectionClips {
                guard !ids.contains(item.id) else { continue }
                if chosen.contains(item.id) {
                    ids.append(item.id)
                } else if let made = makeEntry(item) {
                    extra.append(made)
                    chosen.insert(item.id)
                    ids.append(item.id)
                }
            }
            carried.append(makeCollection(members.collection, entryIDs: ids))
        }
        return (extra, carried)
    }

    private static func makeCollection(_ board: Pinboard, entryIDs: [UUID]) -> QuickInsertCollection {
        QuickInsertCollection(
            id: board.id,
            name: EncodedText.prefix(board.name, maxCharacters: QuickInsertPolicy.maxCollectionNameCharacters),
            symbolName: EncodedText.prefix(
                board.symbolName,
                maxCharacters: WidgetSnapshotPolicy.maxSymbolNameCharacters
            ),
            color: EncodedText.prefix(board.colorHex, maxCharacters: 7),
            entryIDs: entryIDs
        )
    }

    private static func trimmedSource(for item: ClipboardItem, reader: Reader) -> (name: String?, isThisDevice: Bool) {
        let src = reader.source(item)
        let clean = src.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = EncodedText.prefix(clean, maxCharacters: QuickInsertPolicy.maxSourceCharacters)
        return (name.isEmpty ? nil : name, src.isThisDevice)
    }

    private static func makeImageEntry(
        _ item: ClipboardItem, section: QuickInsertEntry.Section, reader: Reader, budgets: inout ExtraBudgets,
        cleanTextCache: CleanTextCache? = nil
    )
    -> QuickInsertEntry? {
        let previewText = item.displayPreviewText
        let previewLength = previewText.utf8.count
        let rawOCR: String?
        if let cached = cleanTextCache?.verifiedImageOCR(for: item, previewLength: previewLength) {
            guard cached.isClean else { return nil }
            rawOCR = cached.ocrText
        } else {
            guard SensitiveContentDetector.detectAnywhere(in: previewText) == nil else {
                cleanTextCache?.storeImageOCR(isClean: false, ocrText: nil, previewLength: previewLength, for: item)
                return nil
            }
            let loadedOCR = reader.recognizedText(item)
            if let loadedOCR, SensitiveContentDetector.detectAnywhere(in: loadedOCR) != nil {
                cleanTextCache?.storeImageOCR(isClean: false, ocrText: nil, previewLength: previewLength, for: item)
                return nil
            }
            cleanTextCache?.storeImageOCR(isClean: true, ocrText: loadedOCR, previewLength: previewLength, for: item)
            rawOCR = loadedOCR
        }
        let revision = reader.thumbnailRevision(item)
        let trimmed = rawOCR?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let ocr = trimmed.isEmpty ? nil : budgets.boundedPictureText(trimmed)
        guard revision != nil || ocr != nil else { return nil }
        let src = trimmedSource(for: item, reader: reader)
        let look = reader.sourceApp(item)
        let made = QuickInsertEntry(
            id: item.id, section: section, kind: .image,
            title: title(of: item, text: ocr ?? ""), text: "",
            expandsOnInsert: false,
            fromAnotherDevice: item.syncOrigin != nil || item.isRemote,
            customTitle: boundedTitle(item.customTitle), ogTitle: nil,
            date: item.timestamp, source: src.name, sourceIsThisDevice: src.isThisDevice,
            recognizedText: ocr, isAnimated: reader.isAnimated(item),
            sourceBundleID: look.bundleID, sourceColorHex: look.colorHex, pictureSignals: item.metadata.pictureSignals,
            thumbnailRevision: revision
        )
        guard budgets.chargeMetadata(of: made) else { return nil }
        budgets.pictures += 1
        budgets.recognizedText += ocr.map(EncodedText.bytes) ?? 0
        return made
    }

    /// What a set spends beside its text budget: pictures' recognized text, every entry's titles and source, and how
    /// many pictures it lists.
    struct ExtraBudgets {
        var pictures = 0
        var recognizedText = 0
        var metadata = 0

        /// A picture's text is never dropped: past the total it is cut shorter, down to `reducedRecognizedTextBytes`.
        func boundedPictureText(_ text: String) -> String? {
            let full = EncodedText.prefix(text, maxBytes: QuickInsertPolicy.maxPictureTextBytes)
            let fits = recognizedText + EncodedText.bytes(full) <= QuickInsertPolicy.maxRecognizedTextBytes
            let cut = fits ? full : EncodedText.prefix(text, maxBytes: QuickInsertPolicy.reducedRecognizedTextBytes)
            return cut.isEmpty ? nil : cut
        }

        mutating func chargeMetadata(of entry: QuickInsertEntry) -> Bool {
            let cost = [entry.title, entry.customTitle, entry.ogTitle, entry.source, entry.detectedLanguage]
                .reduce(entry.entityHint?.encodedMetadataBytes ?? 0) { $0 + EncodedText.bytes($1 ?? "") }
            guard metadata + cost <= QuickInsertPolicy.maxMetadataBytes else { return false }
            metadata += cost
            return true
        }
    }

    static func safeFieldMemory(
        for item: ClipboardItem,
        body: String,
        rememberFillIns: Bool,
        reader: Reader,
        budget: inout Int
    )
    -> [String: String]? {
        guard rememberFillIns, item.sensitivityRaw == nil,
              let raw = reader.fieldMemory(item), !raw.isEmpty else { return nil }
        let validKeys = Set(FillInParser.fields(in: body).map(\.label))
        guard !validKeys.isEmpty else { return nil }
        var kept: [String: String] = [:]
        var used = 0
        for (key, value) in raw.sorted(by: { $0.key < $1.key }) {
            guard validKeys.contains(key), !value.isEmpty,
                  value.utf8.count <= 1024,
                  SensitiveContentDetector.detectAnywhere(in: key) == nil,
                  SensitiveContentDetector.detectAnywhere(in: value) == nil else { continue }
            let pairBytes = EncodedText.bytes(key) + EncodedText.bytes(value)
            guard used + pairBytes <= 2048, pairBytes <= budget else { break }
            kept[key] = value
            used += pairBytes
            budget -= pairBytes
        }
        return kept.isEmpty ? nil : kept
    }

    struct TextEntryDraft {
        let body: String
        let section: QuickInsertEntry.Section
        let isSnippet: Bool
        let fieldMemory: [String: String]?
    }

    static func makeTextEntry(
        _ item: ClipboardItem, draft: TextEntryDraft, reader: Reader, includeEntityHint: Bool
    )
    -> QuickInsertEntry {
        let src = trimmedSource(for: item, reader: reader)
        let look = reader.sourceApp(item)
        let lang = item.type == .code ? item.detectedLanguage.map { EncodedText.prefix($0, maxCharacters: 24) } : nil
        let hint = includeEntityHint && item.type == .text && item.sensitivityRaw == nil
            ? item.metadata.entityHint?.boundedForExport() : nil
        return QuickInsertEntry(
            id: item.id, section: draft.section, kind: item.type,
            title: title(of: item, text: draft.body), text: draft.body, expandsOnInsert: draft.isSnippet,
            fromAnotherDevice: item.syncOrigin != nil || item.isRemote,
            customTitle: boundedTitle(item.customTitle), ogTitle: boundedTitle(item.ogTitle),
            date: item.timestamp, source: src.name, sourceIsThisDevice: src.isThisDevice,
            fieldMemory: draft.fieldMemory, sourceBundleID: look.bundleID, sourceColorHex: look.colorHex,
            detectedLanguage: lang?.isEmpty == true ? nil : lang, entityHint: hint
        )
    }

    static func title(of item: ClipboardItem, text: String) -> String {
        let named = item.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let line = text.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        return boundedTitle(named.isEmpty ? line : named) ?? item.type.presentation.label
    }

    static func boundedTitle(_ title: String?) -> String? {
        title.map { EncodedText.prefix($0, maxCharacters: QuickInsertPolicy.maxTitleCharacters) }
            .flatMap { $0.isEmpty ? nil : $0 }
    }
}

public extension QuickInsertSelection {
    static func defaultSource(for item: ClipboardItem) -> (name: String?, isThisDevice: Bool) {
        if item.isRemote { return (PasteboardCapture.remoteSourceName, false) }
        if let appName = item.knownSourceAppName { return (appName, false) }
        if item.syncOrigin != nil { return (nil, false) }
        return (nil, true)
    }

    static func isEligible(_ item: ClipboardItem, locked: Set<UUID>) -> Bool {
        insertableTypes.contains(item.type) && ShortcutClipSearch.isOfferedOutsidePesto(item, locked: locked)
    }
}
