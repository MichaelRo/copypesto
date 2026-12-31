// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// One clip reduced to compact plain values, so filtering the history for a keystroke reads no SwiftData property at
/// all: a `@Model` getter costs about 0.65 µs, and the shelf used to make some twenty per clip per keystroke.
public struct HistoryRow: Sendable {
    struct Flags: OptionSet, Equatable {
        let rawValue: UInt8
        static let nsfw = Flags(rawValue: 1 << 0)
        static let secret = Flags(rawValue: 1 << 1)
        static let remote = Flags(rawValue: 1 << 2)
        static let pinned = Flags(rawValue: 1 << 3)
        static let template = Flags(rawValue: 1 << 4)
        static let containsDoubleBrace = Flags(rawValue: 1 << 5)
        static let syntheticSnippetsTag = Flags(rawValue: 1 << 6)
    }

    /// Compact 4-bit non-sensitive content shape matching `PredicateRuleSet.contentShape`, cleared with the index on
    /// History Lock / Clear History so smart collections (`Code`, `Links`, `Marked`, `Snippets`) filter in O(N) over
    /// plain rows without faulting `ClipboardItem` or decrypting previews.
    enum ContentShapeCode: UInt8 {
        case unknown = 0
        case text = 1
        case link = 2
        case color = 3
        case file = 4
        case image = 5
        case gif = 6
        case code = 7
        case json = 8
        case curl = 9
        case imageUnknown = 10

        var token: String {
            switch self {
            case .unknown, .text: "text"
            case .link: "link"
            case .color: "color"
            case .file: "file"
            case .image, .imageUnknown: "image"
            case .gif: "gif"
            case .code: "code"
            case .json: "json"
            case .curl: "curl"
            }
        }
    }

    public let id: UUID
    public let modelID: PersistentIdentifier
    let timestamp: Date
    public let copiedAt: Date
    let typeBit: UInt8
    var flags: Flags
    var contentShapeCode: UInt8
    let expiresAt: Date?
    let collectionID: UUID?
    public let collectionOrder: Int?
    let tagsLowercased: [String]
    let mark: ClipMark?

    /// Transient values populated in `init` and replaced by interned table indices when absorbed into `HistoryIndex`.
    var pendingBundleID: String?
    var pendingLanguage: String?
    var bundleIDIndex: UInt16 = 0
    var languageIndex: UInt16 = 0

    /// Transient folded haystack bytes moved into `HistoryIndex.haystackArena` on insertion so 5,000 rows share one
    /// contiguous byte buffer instead of 5,000 separate heap allocations.
    var pendingHaystack: [UInt8]
    var arenaOffset: Int32 = 0
    var arenaLength: Int32 = 0

    static let separator: UInt8 = 0x01

    var isNSFW: Bool {
        flags.contains(.nsfw)
    }

    var isSecret: Bool {
        flags.contains(.secret)
    }

    var isRemote: Bool {
        flags.contains(.remote)
    }

    var isPinned: Bool {
        flags.contains(.pinned)
    }

    var isTemplate: Bool {
        flags.contains(.template)
    }

    var containsDoubleBrace: Bool {
        flags.contains(.containsDoubleBrace)
    }

    var typeRawString: String {
        switch typeBit {
        case 1 << 0: ClipboardType.text.rawValue
        case 1 << 1: ClipboardType.url.rawValue
        case 1 << 2: ClipboardType.image.rawValue
        case 1 << 3: ClipboardType.file.rawValue
        case 1 << 4: ClipboardType.color.rawValue
        case 1 << 5: ClipboardType.code.rawValue
        default: ""
        }
    }

    func hasSameFilterScope(as other: HistoryRow) -> Bool {
        typeBit == other.typeBit
            && bundleIDIndex == other.bundleIDIndex
            && pendingBundleID == other.pendingBundleID
            && flags == other.flags
            && contentShapeCode == other.contentShapeCode
            && expiresAt == other.expiresAt
            && collectionID == other.collectionID
            && collectionOrder == other.collectionOrder
            && copiedAt == other.copiedAt
            && tagsLowercased == other.tagsLowercased
            && mark == other.mark
    }

    static func typeBit(for raw: String) -> UInt8 {
        switch raw {
        case ClipboardType.text.rawValue: 1 << 0
        case ClipboardType.url.rawValue: 1 << 1
        case ClipboardType.image.rawValue: 1 << 2
        case ClipboardType.file.rawValue: 1 << 3
        case ClipboardType.color.rawValue: 1 << 4
        case ClipboardType.code.rawValue: 1 << 5
        default: 1 << 6
        }
    }

    public init(_ item: ClipboardItem, includingText: Bool = true) {
        id = item.id
        modelID = item.persistentModelID
        let ts = item.timestamp
        timestamp = ts
        let rawType = item.typeRaw
        typeBit = Self.typeBit(for: rawType)
        pendingBundleID = item.sourceBundleID
        var rowFlags: Flags = []
        if item.isNSFW { rowFlags.insert(.nsfw) }
        if item.sensitivityRaw != nil { rowFlags.insert(.secret) }
        if item.isRemote { rowFlags.insert(.remote) }
        if item.isPinned { rowFlags.insert(.pinned) }
        let isTemplate = includingText ? item.isTemplate : false
        if isTemplate { rowFlags.insert(.template) }
        expiresAt = item.expiresAt
        collectionID = item.collectionID
        let metadata = item.uncachedMetadata
        copiedAt = metadata.copiedAt ?? ts
        collectionOrder = metadata.collectionOrder
        mark = metadata.mark
        let tags = metadata.tags
        var loweredTags = tags.map { $0.lowercased() }
        if isTemplate, !loweredTags.contains("snippets") {
            loweredTags.append("snippets")
            rowFlags.insert(.syntheticSnippetsTag)
        }
        tagsLowercased = loweredTags
        let detectedLang = item.detectedLanguage
        pendingLanguage = detectedLang?.lowercased()
        guard includingText else {
            flags = rowFlags
            contentShapeCode = Self.staticContentShape(
                typeRaw: rawType, detectedLanguage: detectedLang, isAnimated: metadata.isAnimated
            ).rawValue
            pendingHaystack = []
            return
        }
        let rawPreview = item.uncachedGridPreview
        let rawDisplay = item.sensitivityMaskedPreview == nil ? rawPreview : item.uncachedDisplayPreviewText
        if rawDisplay.contains("{{") {
            rowFlags.insert(.containsDoubleBrace)
        }
        flags = rowFlags
        contentShapeCode = Self.resolveContentShape(
            typeRaw: rawType, detectedLanguage: detectedLang,
            isAnimated: metadata.isAnimated, rawPreview: rawDisplay
        ).rawValue
        pendingHaystack = Self.buildHaystack(
            item: item, rawPreview: rawPreview, metadata: metadata, flags: rowFlags
        )
    }

    private static func staticContentShape(
        typeRaw: String, detectedLanguage: String?, isAnimated: Bool?
    )
    -> ContentShapeCode {
        switch typeRaw {
        case ClipboardType.url.rawValue: .link
        case ClipboardType.color.rawValue: .color
        case ClipboardType.file.rawValue: .file
        case ClipboardType.image.rawValue:
            if let isAnimated { isAnimated ? .gif : .image } else { .imageUnknown }
        default:
            if let lang = detectedLanguage, !lang.isEmpty, lang != ClipboardType.markdownLanguage {
                if lang == "json" { .json } else if lang == "shell" { .unknown } else { .code }
            } else {
                .unknown
            }
        }
    }

    private static func resolveContentShape(
        typeRaw: String, detectedLanguage: String?, isAnimated: Bool?, rawPreview: String
    )
    -> ContentShapeCode {
        let base = staticContentShape(typeRaw: typeRaw, detectedLanguage: detectedLanguage, isAnimated: isAnimated)
        if base != .unknown { return base }
        if isCurlPreview(rawPreview) { return .curl }
        if let lang = detectedLanguage, !lang.isEmpty, lang != ClipboardType.markdownLanguage {
            return .code
        }
        return .text
    }

    private static func isCurlPreview(_ preview: String) -> Bool {
        var trimmed = preview.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("`"), trimmed.hasSuffix("`"), trimmed.count >= 4 {
            trimmed = String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        for prompt in ["$ ", "% ", "\u{276F} "] where trimmed.hasPrefix(prompt) {
            trimmed = String(trimmed.dropFirst(prompt.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        return trimmed.lowercased().hasPrefix("curl ")
    }

    /// Single-decrypt haystack builder: decrypts `gridPreview` once without populating `PreviewTextCache.foldedEntries`
    /// (5,000 dead duplicate strings), matching `ClipboardItem.searchableGridPreview` semantics bit-for-bit.
    private static func buildHaystack(
        item: ClipboardItem,
        rawPreview: String,
        metadata: ItemMetadata,
        flags: Flags
    )
    -> [UInt8] {
        let foldedPreview: String = if let category = item.sensitivity, item.sensitivityMaskedPreview != nil {
            SearchMatching.fold("\(rawPreview) \(category.searchName)")
        } else {
            SearchMatching.fold(rawPreview)
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(foldedPreview.utf8.count + 32)
        bytes.append(contentsOf: foldedPreview.utf8)

        @inline(__always)
        func appendFolded(_ text: String?) {
            bytes.append(Self.separator)
            if let text, !text.isEmpty {
                bytes.append(contentsOf: SearchMatching.fold(text).utf8)
            }
        }
        appendFolded(metadata.customTitle)
        appendFolded(metadata.userNote)
        for tag in metadata.tags {
            appendFolded(tag)
        }
        appendFolded(metadata.ogTitle)
        appendFolded(metadata.ogSiteName)
        if flags.contains(.template) {
            bytes.append(Self.separator)
            bytes.append(contentsOf: "snippets".utf8)
        }
        if !flags.contains(.secret), !flags.contains(.nsfw), metadata.alwaysCovered != true {
            for label in searchableCardLabels(typeRaw: item.typeRaw, text: rawPreview) {
                appendFolded(label)
            }
        }
        return bytes
    }

    /// Synthesized display labels rendered on a non-secret card face (symbol name like "Em Dash", tracking carrier
    /// like "UPS", or smart link provider like "YouTube" / "WhatsApp") so typing any word shown on the card finds it.
    private static func searchableCardLabels(typeRaw: String, text: String) -> [String] {
        switch typeRaw {
        case ClipboardType.text.rawValue:
            let utf8Count = text.utf8.count
            guard utf8Count > 0, utf8Count <= 128 else { return [] }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return [] }
            if trimmed.utf8.count <= 32, let glyph = GlyphSpecimen.parse(trimmed),
               case let .symbol(_, name) = glyph, let name
            {
                return [name]
            }
            // Tracking numbers are 10–34 ASCII alphanumerics without newlines; skip prose clips cheaply.
            if (10...34).contains(trimmed.utf8.count), !trimmed.contains("\n"),
               let entity = EntityCardSpecimen.parseInstant(trimmed),
               case let .tracking(carrier, _, _) = entity
            {
                return [carrier]
            }
            return []
        case ClipboardType.url.rawValue:
            guard let display = LinkDisplay.parse(text) else { return [] }
            let shape = CardSpecimen.linkShape(host: display.host, path: display.rest)
            return shape.searchableProvider.map { [$0] } ?? []
        default:
            return []
        }
    }
}
