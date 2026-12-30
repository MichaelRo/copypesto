// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

struct CardInkOverlay {
    let ink: Color
    let scheme: ColorScheme
    let ageOpacity: Double

    static func onPicture(scheme: ColorScheme) -> CardInkOverlay {
        let ink = scheme == .dark
            ? (Color(hex: BrandPalette.parmesan) ?? .white)
            : (Color(hex: BrandPalette.mortar) ?? .black)
        return CardInkOverlay(ink: ink, scheme: scheme, ageOpacity: PictureScrim.ageOpacity)
    }

    init(ink: Color, scheme: ColorScheme, ageOpacity: Double) {
        self.ink = ink
        self.scheme = scheme
        self.ageOpacity = ageOpacity
    }

    /// On a color the age is full ink: 85% of it falls under 4.5:1 on a mid-luminance fill.
    init(_ ink: CardInk) {
        self.init(ink: ink == .white ? .white : .black, scheme: ink == .white ? .dark : .light, ageOpacity: 1)
    }
}

@MainActor
extension ClipboardCard {
    var pictureOverlay: CardInkOverlay {
        CardInkOverlay.onPicture(scheme: colorScheme)
    }

    // MARK: - The foot glow (ADR 0013)

    /// Whether the card's foot glows: only a card drawn on its fill, never a picture, a color, a covered or a pending
    /// one. `GlassCardModifier` decides the color (the app's, or for an app with none, the theme's, muted).
    func showsFootGlow(for current: CardSpecimen) -> Bool {
        guard concealment.allowsFootGlow, !item.analysisPending, item.type != .image else {
            return false
        }
        switch current {
        case .fullBleedPicture, .fullBleedColor: return false
        default: return true
        }
    }

    var footGlowColorHex: String? {
        item.sourceDominantColorHex
    }

    // MARK: - Which specimen

    var specimen: CardSpecimen {
        let concealed = concealment.isConcealed || hidesItsContent || item.sensitivityRaw != nil || item.analysisPending
        guard !concealed else { return .standard }
        let text = switch item.type {
        case .text, .code, .url: item.cardText
        default: ""
        }
        var picture: CardTreatmentInput.Picture?
        if item.type == .image, let shown = shownThumbnail, let aspect = pictureAspect(shown.image) {
            let signals = item.metadata.pictureSignals
            picture = .init(
                aspectRatio: aspect, isAnimated: shown.isAnimated,
                isScreenCapture: ScreenCaptureApps.isCapture(sourceBundleID: item.sourceBundleID, signals: signals),
                hasTransparency: signals?.hasTransparency == true, pixelSize: item.pixelSize, cardSize: cardDimensions
            )
        }
        return CardSpecimen.decide(CardSpecimenInput(
            type: item.type,
            text: text,
            isConcealed: false,
            isTemplate: item.isTemplate,
            detectedLanguage: detectedLanguage ?? item.detectedLanguage,
            entityHint: item.type == .text ? item.metadata.entityHint : nil,
            linkPictureShown: urlOGImage != nil,
            hasLinkMetadata: trimmedOgTitle != nil || item.ogSiteName != nil || urlFavicon != nil,
            picture: picture,
            colorFill: item.type == .color ? ColorStringDetector.wholeComponents(in: item.gridPreview) : nil,
            backdropIsDark: colorScheme == .dark
        ))
    }

    var treatment: CardTreatment {
        switch specimen {
        case let .fullBleedPicture(fit, isAnimated): .fullBleedPicture(fit, isAnimated: isAnimated)
        case let .fullBleedColor(ink, _): .fullBleedColor(ink)
        case let .shortText(.headline(_, points, _, _)): .largeText(points: points)
        case let .hostFirstLink(link, _): .hostFirstLink(link)
        default: .standard
        }
    }

    // MARK: - Picture and color cards

    func fullBleedPictureCard(fit: PictureFit, isAnimated: Bool) -> some View {
        let over = pictureOverlay
        let signals = item.metadata.pictureSignals
        let needsMatte = fit == .fit && signals?.needsAdaptiveMatte(onDarkCard: colorScheme == .dark) == true
        return ZStack(alignment: .top) {
            if needsMatte {
                adaptiveStudioMatte
            } else {
                surface
            }
            if fit == .fit, !needsMatte, let shown = shownThumbnail,
               PictureBackdrop.decide(hasTransparency: signals?.hasTransparency == true)
               == .blurredCopy
            {
                pictureBackdrop(shown.image, preRendered: shown.backdrop)
            }
            pictureLayer(fit: fit, hasMatte: needsMatte)
            contentFirstChrome(
                MetaLineStyle(over: over, onPicture: true, showsGIF: isAnimated),
                title: trimmedCustomTitle,
                label: nil,
                colorFill: nil
            )
        }
    }

    private var adaptiveStudioMatte: some View {
        let matte = colorScheme == .dark ? Color(white: 0.78) : Color(white: 0.24)
        return MicroDotAlphaGrid(customBase: matte, darkDots: colorScheme == .dark)
    }

    /// A link's picture card draws the person's title and the page title together on its gradient (`urlImageBody`), so
    /// the line of facts carries no chip of its own (ADR 0015).
    var fullBleedLinkChromeTitle: String? {
        nil
    }

    var fullBleedLinkCard: some View {
        let over = pictureOverlay
        return ZStack(alignment: .top) {
            surface
            urlImageBody
            contentFirstChrome(
                MetaLineStyle(over: over, onPicture: true, showsGIF: urlOGImageIsAnimated),
                title: fullBleedLinkChromeTitle,
                label: nil,
                colorFill: nil
            )
        }
    }

    /// Computes WCAG-compliant ink for a full-bleed color card. Translucent horizontal-split swatches place all text
    /// on the 100% opaque bottom half, so ink is chosen against the opaque RGB channels.
    static func colorCardInk(for fill: HexColorComponents, backdropIsDark: Bool) -> CardInk {
        let target = fill.hasTranslucentAlpha
            ? HexColorComponents(red: fill.red, green: fill.green, blue: fill.blue, alpha: 1)
            : fill
        return CardInk.forFill(target, backdropIsDark: backdropIsDark)
    }

    func fullBleedColorCard(ink: CardInk, fill: HexColorComponents) -> some View {
        let resolvedInk = fill.hasTranslucentAlpha
            ? Self.colorCardInk(for: fill, backdropIsDark: colorScheme == .dark)
            : ink
        let over = CardInkOverlay(resolvedInk)
        let label = CardPreviewText.display(item.gridPreview)
        return ZStack(alignment: .top) {
            ColorSwatchBackdrop(
                fill: fill,
                swatchColor: detectedColor ?? Color.purple.opacity(0.5),
                cornerRadius: 12
            )
            contentFirstChrome(
                MetaLineStyle(over: over),
                title: trimmedCustomTitle,
                label: label,
                colorFill: fill
            )
        }
    }

    /// The stored pixel size first (the picture's own shape), the thumbnail's when the clip has none.
    private func pictureAspect(_ image: NSImage) -> Double? {
        if let size = item.pixelSize { return Double(size.width / size.height) }
        return image.size.height > 0 ? Double(image.size.width / image.size.height) : nil
    }

    /// The band a fitted picture clears: the line of facts, and a title's chip above it.
    private var pictureFooterBand: CGFloat {
        CardLayout.footerReserve + (trimmedCustomTitle == nil ? 0 : 20)
    }

    @ViewBuilder
    private func pictureLayer(fit: PictureFit, hasMatte: Bool) -> some View {
        if let shown = shownThumbnail {
            let aspect = pictureAspect(shown.image) ?? 1
            switch fit {
            case .fill, .fillFromTop:
                Color.clear
                    .overlay(alignment: fit == .fillFromTop ? .top : .center) {
                        pictureImage(shown, aspect: aspect, contentMode: .fill)
                    }
                    .clipped()
            case .fit:
                let band = pictureFooterBand
                let pixels = item.pixelSize
                let placement = PictureFrameLayout { size in
                    PictureFrame.fitted(aspectRatio: aspect, in: size, footerBand: band, pixelSize: pixels)
                }
                let isTransparent = item.metadata.pictureSignals?.hasTransparency == true
                placement {
                    pictureImage(shown, aspect: aspect, contentMode: .fill)
                        .clipShape(RoundedRectangle(cornerRadius: isTransparent ? 0 : 6, style: .continuous))
                        .background {
                            if !isTransparent {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(surface)
                                    .shadow(color: .black.opacity(0.14), radius: 4, y: 1.5)
                            }
                        }
                        .overlay {
                            if !isTransparent, !hasMatte {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
                            }
                        }
                }
            }
        }
    }

    @ViewBuilder
    private func pictureImage(
        _ shown: ShownThumbnail, aspect: Double, contentMode: ContentMode
    )
    -> some View {
        if shown.isAnimated {
            AnimatedImageView(image: shown.image, animates: playsAnimations, aspectFit: contentMode == .fit)
                .aspectRatio(aspect, contentMode: contentMode)
        } else if item.pixelSize.map(PictureFrame.drawsPixelsSharp) == true {
            Image(nsImage: shown.image)
                .resizable()
                .interpolation(.none)
                .aspectRatio(aspect, contentMode: contentMode)
        } else {
            Image(nsImage: shown.image)
                .resizable()
                .aspectRatio(aspect, contentMode: contentMode)
        }
    }

    @ViewBuilder
    private func pictureBackdrop(_ image: NSImage, preRendered: NSImage?) -> some View {
        if let preRendered {
            Color.clear
                .overlay {
                    Image(nsImage: preRendered)
                        .resizable()
                        .interpolation(.medium)
                        .aspectRatio(contentMode: .fill)
                }
                .clipped()
                .overlay(Color.black.opacity(0.35))
        } else {
            Color.clear
                .overlay {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
                .clipped()
                .blur(radius: 14, opaque: true)
                .overlay(Color.black.opacity(0.35))
                .clipped()
        }
    }

    private func contentFirstChrome(
        _ style: MetaLineStyle, title: String?, label: String?, colorFill: HexColorComponents?
    )
    -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            if style.onPicture, let over = style.over {
                pictureTitlePill(title: title, over: over)
            }
            if let label, let over = style.over {
                colorLabel(label, title: title, fill: colorFill, over: over)
            }
            metaLine(style)
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
        }
    }

    /// Rename keeps the card's own layout: the field takes the title's place (ADR 0015).
    @ViewBuilder
    private func pictureTitlePill(title: String?, over: CardInkOverlay) -> some View {
        if isRenamingTitle {
            renameOverlay
                .foregroundStyle(over.ink)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    surface.opacity(PictureScrim.pillOpacity),
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
                .environment(\.colorScheme, over.scheme)
                .padding(.horizontal, 10)
                .padding(.bottom, 4)
        } else if let title {
            renameableTitleChip {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(over.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        surface.opacity(PictureScrim.pillOpacity),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.32), lineWidth: 1)
                    }
                    .environment(\.colorScheme, over.scheme)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
        }
    }

    @ViewBuilder
    private func colorLabel(
        _ label: String, title: String?, fill: HexColorComponents?, over: CardInkOverlay
    )
    -> some View {
        if isRenamingTitle {
            renameOverlay
                .foregroundStyle(over.ink)
                .environment(\.colorScheme, over.scheme)
                .padding(.horizontal, 12)
                .padding(.bottom, 2)
        } else if let title {
            renameableTitleChip {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(over.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 2)
        }
        if let fill, label.contains("(") {
            Text(fill.opaqueHexString)
                .scaledFont(size: 10, weight: .semibold, design: .monospaced, maxScale: 1.1)
                .foregroundStyle(over.ink.opacity(0.78))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.bottom, 1)
        }
        Text(label)
            .scaledFont(
                size: bodySize(CGFloat(CardInk.labelPoints(forLength: label.count))),
                weight: .semibold,
                design: .monospaced,
                maxScale: 1.15
            )
            .foregroundStyle(over.ink)
            .lineLimit(2)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
    }

    // MARK: - Short text and links

    func largeTextBody(points: Double) -> some View {
        let shown = bodySize(CGFloat(points))
        let hasTitle = hasTopTitleSlot
        let spaceAboveCaps = Self.spaceAboveCaps(size: shown, weight: .semibold)
        let extra = hasTitle ? 0 : CardLayout.largeTextTopPadding(spaceAboveCaps: spaceAboveCaps)
        let lines = CardTreatment.largeTextLineLimit(
            points: Double(shown),
            heightBudget: Double(CardLayout.textHeightBudget(for: cardDimensions, hasTitle: hasTitle) - extra),
            maxLines: CardTreatment.maxLines(forPoints: points)
        )
        let text = CardPreviewText.display(item.gridPreview)
        let shownText = item.isTemplate ? text : CardPreviewText.withBreakOpportunities(text)
        let isSingleDelimitedToken = !text.contains(where: \.isWhitespace) && shownText != text
        let directionSource = item.isTemplate ? SnippetCardText.plain(text) : text
        let direction: LayoutDirection? = switch TextDirection.forClip(type: item.type, text: directionSource) {
        case .leftToRight: .leftToRight
        case .rightToLeft: .rightToLeft
        case nil: nil
        }
        return Text(item.isTemplate ? SnippetCardText.tinted(shownText, accent) : AttributedString(shownText))
            .scaledFont(size: shown, weight: .semibold, maxScale: Self.largeTextHeadroom)
            .foregroundStyle(.primary.opacity(0.92))
            .lineLimit(lines)
            .minimumScaleFactor(isSingleDelimitedToken ? 0.78 : 1.0)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.top, extra)
            .environment(\.layoutDirection, direction ?? layoutDirection)
    }

    func hostFirstBody(_ link: LinkDisplay) -> some View {
        let hostPoints = bodySize(CGFloat(LinkDisplay.hostPoints(forLength: link.host.count)))
        let pathPoints = bodySize(11)
        let hasTitle = hasTopTitleSlot
        let extra = hasTitle ? 0 : CardLayout.largeTextTopPadding(spaceAboveCaps: Self.spaceAboveCaps(
            size: hostPoints,
            weight: .semibold
        ))
        let pathLines = LinkDisplay.pathLineLimit(
            hostPoints: Double(hostPoints),
            pathPoints: Double(pathPoints),
            heightBudget: Double(CardLayout.textHeightBudget(for: cardDimensions, hasTitle: hasTitle) - extra)
        )
        return VStack(alignment: .leading, spacing: 4) {
            Text(link.host)
                .scaledFont(size: hostPoints, weight: .semibold, maxScale: Self.largeTextHeadroom)
                .foregroundStyle(.primary.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(LinkDisplay.hostMinimumScale)
                .truncationMode(.tail)
            if !link.rest.isEmpty, pathLines > 0 {
                Text(link.rest)
                    .scaledFont(size: pathPoints, maxScale: 1.0)
                    .pestoQuiet()
                    .lineLimit(pathLines)
                    .truncationMode(.middle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.top, extra)
        .environment(\.layoutDirection, .leftToRight)
    }

    /// The gap between the top of a first line's box and the top of its capital letters, from the font itself.
    private static func spaceAboveCaps(size: CGFloat, weight: Font.Weight) -> CGFloat {
        let font = NSFont.systemFont(ofSize: size, weight: weight == .semibold ? .semibold : .regular)
        return max(0, font.ascender - font.capHeight)
    }

    /// Fixed sizes grow with the card, never with the text-size setting: the step would overflow a fixed card.
    static var largeTextHeadroom: Double {
        1.0
    }
}
