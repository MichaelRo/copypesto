// SPDX-License-Identifier: MIT
import Foundation

/// Inputs to `CardSpecimen.decide(_:)`. Gate 0 invariant: `isConcealed` MUST be `true` whenever a card is covered for
/// screen sharing, blurred by the content filter, masked as a secret (`sensitivityRaw != nil`), or pending analysis.
public struct CardSpecimenInput: Sendable {
    public let type: ClipboardType
    public let text: String
    public let isConcealed: Bool
    public let isTemplate: Bool
    public let detectedLanguage: String?
    public let entityHint: EntityCardSpecimen?
    public let linkPictureShown: Bool
    public let hasLinkMetadata: Bool
    public let picture: CardTreatmentInput.Picture?
    public let colorFill: HexColorComponents?
    public let backdropIsDark: Bool

    public init(
        type: ClipboardType,
        text: String,
        isConcealed: Bool,
        isTemplate: Bool = false,
        detectedLanguage: String? = nil,
        entityHint: EntityCardSpecimen? = nil,
        linkPictureShown: Bool = false,
        hasLinkMetadata: Bool = false,
        picture: CardTreatmentInput.Picture? = nil,
        colorFill: HexColorComponents? = nil,
        backdropIsDark: Bool = false
    ) {
        self.type = type
        self.text = text
        self.isConcealed = isConcealed
        self.isTemplate = isTemplate
        self.detectedLanguage = detectedLanguage
        self.entityHint = entityHint
        self.linkPictureShown = linkPictureShown
        self.hasLinkMetadata = hasLinkMetadata
        self.picture = picture
        self.colorFill = colorFill
        self.backdropIsDark = backdropIsDark
    }
}

/// Canonical cross-platform clip card specimen decision engine (PR B) shared by Mac, iOS/iPadOS, Keyboard, AutoFill,
/// and Widgets. Every text/code/link/entity classification is `StringMemo`-cached with bounded 500-char keys
/// (`< 0.05 ms` warm/cold), purged on History Lock / Clear History (`clearCache()`), and runs strictly AFTER
/// concealment gates (`isConcealed == true` always returns `.standard`).
public enum CardSpecimen: Equatable, Sendable {
    case standard
    case fullBleedPicture(PictureFit, isAnimated: Bool)
    case fullBleedColor(ink: CardInk, fill: HexColorComponents)
    case glyph(GlyphSpecimen)
    case shortText(ShortTextSpecimen)
    case entity(EntityCardSpecimen)
    case table(TabularSpecimen)
    case structuredText(StructuredTextPreview)
    case code(CodeCardSpecimen)
    case hostFirstLink(LinkDisplay, shape: LinkShape)

    /// True when the specimen displays the entire clip on its face, so the footer omits redundant character counts.
    public var showsWholeClip: Bool {
        switch self {
        case .glyph, .shortText, .entity: true
        default: false
        }
    }

    private struct CodeKey: Hashable {
        let language: String?
        let text: String
    }

    private struct LinkKey: Hashable {
        let host: String
        let path: String
        let isSlackThread: Bool
    }

    private static let textMemo = StringMemo<CardSpecimen>(capacity: 512)
    private static let codeMemo = BoundedMemo<CodeKey, CodeCardSpecimen>(capacity: 256)
    private static let linkShapeMemo = BoundedMemo<LinkKey, LinkShape>(capacity: 256)

    /// Purges all cached plaintext specimen keys and values on History Lock, Clear History, Clear Everything,
    /// Treat-as-Secret, and text mutations (ADR 0002, ADR 0003).
    public static func clearCache() {
        textMemo.clear()
        codeMemo.clear()
        linkShapeMemo.clear()
        CardTreatment.clearCache()
        LinkDisplay.clearCache()
    }

    public static func decide(_ input: CardSpecimenInput) -> CardSpecimen {
        guard !input.isConcealed else { return .standard }
        if input.isTemplate, input.type == .text || input.type == .code { return .standard }
        switch input.type {
        case .image:
            guard let picture = input.picture else { return .standard }
            return .fullBleedPicture(picture.fit, isAnimated: picture.isAnimated)
        case .color:
            guard let fill = input.colorFill else { return .standard }
            return .fullBleedColor(
                ink: CardInk.forFill(fill, backdropIsDark: input.backdropIsDark),
                fill: fill
            )
        case .url:
            guard !input.linkPictureShown, !input.hasLinkMetadata,
                  let link = LinkDisplay.parse(input.text) else { return .standard }
            let isThread = LinkDisplay.isSlackThread(in: input.text)
            let shape = linkShape(host: link.host, path: link.rest, isSlackThread: isThread)
            return .hostFirstLink(link, shape: shape)
        case .code:
            return .code(codeSpecimen(for: input.text, language: input.detectedLanguage))
        case .text:
            return decideText(input)
        case .file:
            return .standard
        }
    }

    private static func decideText(_ input: CardSpecimenInput) -> CardSpecimen {
        if input.isTemplate { return .standard }
        let bounded = boundedPreview(input.text)
        let pure = textMemo.value(for: bounded) {
            if let glyph = GlyphSpecimen.parse(bounded) { return .glyph(glyph) }
            if let gitSSH = parseGitSSHLink(bounded) { return gitSSH }
            if let instantEntity = EntityCardSpecimen.parseInstant(bounded) { return .entity(instantEntity) }
            if let table = TabularSpecimen.parse(bounded) { return .table(table) }
            if let structured = StructuredTextPreview.parse(bounded) { return .structuredText(structured) }
            if let short = ShortTextSpecimen.parse(bounded) { return .shortText(short) }
            return .standard
        }
        if let cachedHint = input.entityHint {
            switch pure {
            case .glyph, .entity, .table, .structuredText:
                return pure
            default:
                return .entity(cachedHint)
            }
        }
        return pure
    }

    public static func codeSpecimen(for text: String, language: String? = nil) -> CodeCardSpecimen {
        let bounded = boundedPreview(text)
        let key = CodeKey(language: language, text: bounded)
        return codeMemo.value(for: key) { CodeCardSpecimen.parse(bounded, language: language) }
    }

    public static func linkShape(host: String, path: String, isSlackThread: Bool = false) -> LinkShape {
        let key = LinkKey(host: host, path: path, isSlackThread: isSlackThread)
        return linkShapeMemo.value(for: key) {
            LinkShape.parse(host: host, path: path, isSlackThread: isSlackThread)
        }
    }

    private static let gitSSHRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^git@([a-z0-9.-]+\.[a-z]{2,}):([A-Za-z0-9._-]+)/([A-Za-z0-9._-]+?)(?:\.git)?$"#
    )

    /// Parses Git SSH clone URLs (`git@github.com:MichaelRo/copypesto.git`) as a repository specimen while keeping the
    /// clip type `.text` (zero network fetches).
    private static func parseGitSSHLink(_ raw: String) -> CardSpecimen? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("git@"), trimmed.count <= 200, !trimmed.contains(where: \.isWhitespace),
              let regex = gitSSHRegex,
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let hostRange = Range(match.range(at: 1), in: trimmed),
              let ownerRange = Range(match.range(at: 2), in: trimmed),
              let repoRange = Range(match.range(at: 3), in: trimmed) else { return nil }
        let host = String(trimmed[hostRange]).lowercased()
        let owner = String(trimmed[ownerRange])
        let repo = String(trimmed[repoRange])
        let display = LinkDisplay(host: host, rest: "/\(owner)/\(repo)")
        return .hostFirstLink(display, shape: .repository(host: host, owner: owner, repo: repo, detail: "SSH"))
    }

    private static func boundedPreview(_ text: String) -> String {
        guard text.utf8.count > CardPreviewText.previewLength else { return text }
        guard let cut = text.index(
            text.startIndex,
            offsetBy: CardPreviewText.previewLength,
            limitedBy: text.endIndex
        ) else {
            return text
        }
        return String(text[..<cut])
    }
}
