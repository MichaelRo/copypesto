// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif

public enum CardFace: Equatable {
    case covered(isSecret: Bool)
    case shownSecret
    case shownSecretPicture
    case picture(PictureFit, isAnimated: Bool)
    case linkPicture
    case color(HexColorComponents, ink: CardInk)
    case glyph(GlyphSpecimen)
    case shortText(ShortTextSpecimen)
    case entity(EntityCardSpecimen)
    case table(TabularSpecimen)
    case structuredText(StructuredTextPreview)
    case link(LinkDisplay, LinkShape)
    case code(CodeCardSpecimen)
    case file
    case text

    public struct Input {
        public var type: ClipboardType
        public var text: String
        public var isConcealed: Bool
        public var isSecret = false
        public var isTemplate = false
        public var detectedLanguage: String?
        public var entityHint: EntityCardSpecimen?
        public var pictureAspect: Double?
        public var isAnimated = false
        public var isScreenCapture = false
        public var hasTransparency = false
        public var pixelSize: CGSize?
        public var cardSize: CGSize?
        public var hasLinkPicture = false
        public var hasLinkMetadata = false
        public var isDark = false

        public init(
            type: ClipboardType,
            text: String,
            isConcealed: Bool,
            isSecret: Bool = false,
            isTemplate: Bool = false,
            detectedLanguage: String? = nil,
            entityHint: EntityCardSpecimen? = nil,
            pictureAspect: Double? = nil,
            isAnimated: Bool = false,
            isScreenCapture: Bool = false,
            hasTransparency: Bool = false,
            pixelSize: CGSize? = nil,
            cardSize: CGSize? = nil,
            hasLinkPicture: Bool = false,
            hasLinkMetadata: Bool = false,
            isDark: Bool = false
        ) {
            self.type = type
            self.text = text
            self.isConcealed = isConcealed
            self.isSecret = isSecret
            self.isTemplate = isTemplate
            self.detectedLanguage = detectedLanguage
            self.entityHint = entityHint
            self.pictureAspect = pictureAspect
            self.isAnimated = isAnimated
            self.isScreenCapture = isScreenCapture
            self.hasTransparency = hasTransparency
            self.pixelSize = pixelSize
            self.cardSize = cardSize
            self.hasLinkPicture = hasLinkPicture
            self.hasLinkMetadata = hasLinkMetadata
            self.isDark = isDark
        }
    }

    public static func decide(_ input: Input) -> CardFace {
        if input.isConcealed { return .covered(isSecret: input.isSecret) }
        if input.isSecret { return input.type == .image ? .shownSecretPicture : .shownSecret }
        if input.type == .url, input.hasLinkPicture { return .linkPicture }
        let colorFill = input.type == .color ? ColorLiteralParser.color(fromWholeString: input.text) : nil
        let specimen = CardSpecimen.decide(CardSpecimenInput(
            type: input.type,
            text: input.text,
            isConcealed: false,
            isTemplate: input.isTemplate,
            detectedLanguage: input.detectedLanguage,
            entityHint: input.entityHint,
            linkPictureShown: false,
            hasLinkMetadata: false,
            picture: input.pictureAspect.map {
                .init(
                    aspectRatio: $0, isAnimated: input.isAnimated, isScreenCapture: input.isScreenCapture,
                    hasTransparency: input.hasTransparency, pixelSize: input.pixelSize, cardSize: input.cardSize
                )
            },
            colorFill: colorFill,
            backdropIsDark: input.isDark
        ))
        return face(for: specimen, input: input)
    }

    private static func face(for specimen: CardSpecimen, input: Input) -> CardFace {
        switch specimen {
        case let .fullBleedPicture(fit, isAnimated):
            .picture(fit, isAnimated: isAnimated)
        case let .fullBleedColor(ink, fill):
            .color(fill, ink: ink)
        case let .glyph(glyph):
            .glyph(glyph)
        case let .shortText(short):
            .shortText(short)
        case let .entity(entity):
            .entity(entity)
        case let .table(table):
            .table(table)
        case let .structuredText(structured):
            .structuredText(structured)
        case let .code(code):
            .code(code)
        case let .hostFirstLink(link, shape):
            .link(link, shape)
        case .standard:
            standard(input)
        }
    }

    private static func standard(_ input: Input) -> CardFace {
        switch input.type {
        case .image:
            return .picture(.fit, isAnimated: input.isAnimated)
        case .url:
            if input.hasLinkPicture { return .linkPicture }
            if let link = LinkDisplay.parse(input.text) {
                return .link(link, CardSpecimen.linkShape(host: link.host, path: link.rest))
            }
            return .text
        case .code:
            return input.isTemplate
                ? .text
                : .code(CardSpecimen.codeSpecimen(for: input.text, language: input.detectedLanguage))
        case .file:
            return .file
        case .text, .color:
            return .text
        }
    }

    /// What a card writes above its content: the person's title as a kicker, and for a link its page title beside it
    /// (ADR 0015). A cover keeps the person's title (a name is not the secret) and hides the page title; the
    /// screen-share cover and Hide Clip Contents (`showsPersonTitle` false) show neither.
    public static func faceTitles(
        type: ClipboardType,
        isConcealed: Bool,
        showsPersonTitle: Bool,
        customTitle: String?,
        ogTitle: String?
    )
    -> (kicker: String?, pageTitle: String?) {
        let person = showsPersonTitle ? CardTitles.clean(customTitle) : nil
        guard type == .url else { return (person, nil) }
        let titles = CardTitles.link(custom: person, og: ogTitle, concealed: isConcealed)
        return showsPersonTitle ? titles : (nil, nil)
    }

    public static func showsCustomTitleOnFace(showsPersonTitle: Bool, customTitle: String?) -> Bool {
        showsPersonTitle && CardTitles.clean(customTitle) != nil
    }
}
