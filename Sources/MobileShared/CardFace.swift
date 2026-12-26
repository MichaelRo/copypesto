// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import PestoCore

enum CardFace: Equatable {
    case covered(isSecret: Bool)
    case shownSecret
    case shownSecretPicture
    case picture(PictureFit, isAnimated: Bool)
    case linkPicture
    case color(HexColorComponents, ink: CardInk)
    case glyph
    case largeText(points: Double)
    case link(LinkDisplay)
    case code
    case file
    case text

    struct Input {
        var type: ClipboardType
        var text: String
        var isConcealed: Bool
        var isSecret = false
        var pictureAspect: Double?
        var isAnimated = false
        var isScreenCapture = false
        var hasTransparency = false
        var pixelSize: CGSize?
        var cardSize: CGSize?
        var hasLinkPicture = false
        var isDark = false
    }

    static func decide(_ input: Input) -> CardFace {
        if input.isConcealed { return .covered(isSecret: input.isSecret) }
        if input.isSecret { return input.type == .image ? .shownSecretPicture : .shownSecret }
        let colorFill = input.type == .color ? ColorLiteralParser.color(fromWholeString: input.text) : nil
        let treatment = CardTreatment.decide(CardTreatmentInput(
            type: input.type,
            text: input.text,
            isConcealed: false,
            picture: input.pictureAspect.map {
                .init(
                    aspectRatio: $0, isAnimated: input.isAnimated, isScreenCapture: input.isScreenCapture,
                    hasTransparency: input.hasTransparency, pixelSize: input.pixelSize, cardSize: input.cardSize
                )
            },
            linkPictureShown: input.hasLinkPicture,
            hasLinkMetadata: false,
            colorFill: colorFill,
            backdropIsDark: input.isDark
        ))
        switch treatment {
        case let .fullBleedPicture(fit, isAnimated):
            return .picture(fit, isAnimated: isAnimated)
        case let .fullBleedColor(ink):
            return colorFill.map { .color($0, ink: ink) } ?? .text
        case let .largeText(points):
            return .largeText(points: points)
        case let .hostFirstLink(link):
            return .link(link)
        case .standard:
            return standard(input)
        }
    }

    private static func standard(_ input: Input) -> CardFace {
        switch input.type {
        case .image: .picture(.fit, isAnimated: input.isAnimated)
        case .url: input.hasLinkPicture ? .linkPicture : .text
        case .code: .code
        case .file: .file
        case .text: CardPreviewText.isSingleGlyph(CardPreviewText.display(input.text)) ? .glyph : .text
        case .color: .text
        }
    }

    /// What a card writes above its content: the person's title as a kicker, and for a link its page title beside it
    /// (ADR 0015). A cover keeps the person's title (a name is not the secret) and hides the page title; the
    /// screen-share cover and Hide Clip Contents (`showsPersonTitle` false) show neither.
    static func faceTitles(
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

    static func showsCustomTitleOnFace(showsPersonTitle: Bool, customTitle: String?) -> Bool {
        showsPersonTitle && CardTitles.clean(customTitle) != nil
    }
}
