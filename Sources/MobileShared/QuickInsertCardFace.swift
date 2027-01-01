// SPDX-License-Identifier: MIT
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif
import SwiftUI
import UIKit

/// A clip of the quick-insert set drawn as Pesto's card (ADR 0022): the card's white (white at 10 percent in dark) with
/// its hairline, the face `CardFace` decides, the foot glow in the app's color (ADR 0013) and one foot line led by the
/// app's icon. The keyboard, the AutoFill picker and the keyboard's size preview all draw this one card.
public struct QuickInsertCardFace: View, Equatable {
    public let entry: QuickInsertEntry
    public let size: CGSize
    public let theme: WidgetSnapshot.Theme
    public var appIcon: Data?
    /// A title is shown on the face as it is in a collection; the AutoFill picker's All list leaves it to the foot.
    public var inCollection = true
    public var picture: UIImage?
    public var backdrop: UIImage?
    public var animatedGIF: Data?
    public var hasShadow = false
    /// The keyboard can only copy a picture, where it inserts a text: the mark says so before the tap.
    public var copyMark = CopyMark.none

    /// `hidden` keeps the mark's room while the keyboard says what a tap did.
    public enum CopyMark: Sendable {
        case none, shown, hidden
    }

    public init(
        entry: QuickInsertEntry,
        size: CGSize,
        theme: WidgetSnapshot.Theme,
        appIcon: Data? = nil,
        inCollection: Bool = true,
        picture: UIImage? = nil,
        backdrop: UIImage? = nil,
        animatedGIF: Data? = nil,
        hasShadow: Bool = false,
        copyMark: CopyMark = .none
    ) {
        self.entry = entry
        self.size = size
        self.theme = theme
        self.appIcon = appIcon
        self.inCollection = inCollection
        self.picture = picture
        self.backdrop = backdrop
        self.animatedGIF = animatedGIF
        self.hasShadow = hasShadow
        self.copyMark = copyMark
    }

    public nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.entry == rhs.entry
            && lhs.size == rhs.size
            && lhs.theme == rhs.theme
            && lhs.inCollection == rhs.inCollection
            && lhs.hasShadow == rhs.hasShadow
            && lhs.copyMark == rhs.copyMark
            && lhs.picture === rhs.picture
            && lhs.backdrop === rhs.backdrop
            && lhs.appIcon?.count == rhs.appIcon?.count
            && lhs.appIcon.map(AppIconImages.fastFingerprint(of:)) == rhs.appIcon
            .map(AppIconImages.fastFingerprint(of:))
            && lhs.animatedGIF?.count == rhs.animatedGIF?.count
            && lhs.animatedGIF.map(AppIconImages.fastFingerprint(of:))
            == rhs.animatedGIF.map(AppIconImages.fastFingerprint(of:))
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.pestoSurface) private var surface
    @Environment(\.pestoAccent) private var accent
    @Environment(\.pestoCardFill) private var themeCardFill

    public static let shape = RoundedRectangle(cornerRadius: CardGridLayout.cornerRadius, style: .continuous)

    public var body: some View {
        let metrics = CardMetrics(width: size.width, height: size.height, typeSize: typeSize)
        let displayBody = Self.displayBody(of: entry)
        let aspect = picture.map { Double($0.size.width / max($0.size.height, 1)) }
        let face = CardFace.decide(.init(
            type: entry.kind,
            text: displayBody,
            isConcealed: false,
            isTemplate: entry.expandsOnInsert,
            detectedLanguage: entry.detectedLanguage,
            entityHint: entry.entityHint,
            pictureAspect: aspect,
            isAnimated: entry.isAnimated,
            isScreenCapture: ScreenCaptureApps.isCapture(
                sourceBundleID: entry.sourceBundleID, signals: entry.pictureSignals
            ),
            hasTransparency: entry.pictureSignals?.hasTransparency == true,
            pixelSize: picture?.size,
            cardSize: size,
            isDark: colorScheme == .dark
        ))
        let titles = CardFace.faceTitles(
            type: entry.kind, isConcealed: false, showsPersonTitle: inCollection,
            customTitle: entry.customTitle, ogTitle: entry.ogTitle
        )
        let showsTitleOnFace = CardFace.showsCustomTitleOnFace(
            showsPersonTitle: inCollection, customTitle: entry.customTitle
        )

        cardBody(
            face: face,
            displayBody: displayBody,
            titles: titles,
            showsTitleOnFace: showsTitleOnFace,
            metrics: metrics
        )
        .frame(width: size.width, height: size.height)
        .background {
            cardBackground(for: face)
        }
        .clipShape(Self.shape)
        .overlay {
            Self.shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.45 : 0.14), lineWidth: 0.75)
        }
    }

    /// A snippet that needs nothing from the person shows what it will insert; one that asks shows the names of what it
    /// asks.
    public static func displayBody(of entry: QuickInsertEntry) -> String {
        guard entry.expandsOnInsert else { return entry.text }
        return TemplateExpander.fillsWithoutAsking(entry.text)
            ? entry.insertionText() : SnippetCardText.plain(entry.text)
    }

    @ViewBuilder
    private func cardBackground(for face: CardFace) -> some View {
        let fill = themeCardFill ?? (colorScheme == .dark ? Color(uiColor: .secondarySystemGroupedBackground) : .white)
        let clipped = ZStack {
            fill
            if CardGlowLayer.shows(on: face) { CardGlowLayer(glow: glow, reach: glowReach) }
        }
        .clipShape(Self.shape)
        if hasShadow {
            clipped.shadow(color: .black.opacity(colorScheme == .dark ? 0.22 : 0.07), radius: 3, y: 1)
        } else {
            clipped
        }
    }

    private func plainBodySource() -> (raw: String, isSnippet: Bool) {
        let asks = entry.expandsOnInsert && !TemplateExpander.fillsWithoutAsking(entry.text)
        return (asks ? entry.text : Self.displayBody(of: entry), asks)
    }

    /// The glow's stops are set for a card of the app's shape; on the keyboard's short card 40 percent of the height
    /// is too little to read, so they stretch.
    private var glowReach: Double {
        size.height < 140 ? 1.5 : 1
    }

    private var glow: CardGlow? {
        let isDark = colorScheme == .dark
        return CardGlow.decide(
            colorHex: entry.sourceColorHex, themeAccentHex: theme.accent(dark: isDark), isDark: isDark,
            isGlass: false, increaseContrast: contrast == .increased, isSelected: false
        )
    }

    @ViewBuilder
    private func cardBody(
        face: CardFace, displayBody: String, titles: (kicker: String?, pageTitle: String?), showsTitleOnFace: Bool,
        metrics: CardMetrics
    )
    -> some View {
        let title = titles.kicker
        let pageTitle = titles.pageTitle
        let contentDirection = CardBodyText.direction(for: entry.kind, text: displayBody)
        switch face {
        case let .picture(fit, _):
            pictureBody(fit: fit, title: title, showsTitleOnFace: showsTitleOnFace)
        case let .color(fill, ink):
            let resolvedInk = ColorCardFace<AnyView>.resolvedInk(for: fill, fallback: ink, isDark: colorScheme == .dark)
            ColorCardFace(text: displayBody, fill: fill, ink: resolvedInk, metrics: metrics, title: title) {
                footLine(ink: resolvedInk == .white ? .white : .black, showsTitleOnFace: showsTitleOnFace)
            }
        case let .glyph(glyph):
            framed(title: title, showsTitleOnFace: showsTitleOnFace, metrics: metrics) {
                MobileGlyphSpecimenView(specimen: glyph, metrics: metrics)
            }
        case let .shortText(short):
            framed(title: title, showsTitleOnFace: showsTitleOnFace, metrics: metrics) {
                MobileShortTextSpecimenView(specimen: short, metrics: metrics, hasTitle: title != nil)
            }
        case let .entity(entity):
            framed(title: title, showsTitleOnFace: showsTitleOnFace, metrics: metrics) {
                MobileEntitySpecimenView(specimen: entity, metrics: metrics)
            }
        case let .table(table):
            framed(title: title, showsTitleOnFace: showsTitleOnFace, metrics: metrics) {
                MobileTabularView(table: table, metrics: metrics)
            }
        case let .structuredText(structured):
            framed(title: title, showsTitleOnFace: showsTitleOnFace, metrics: metrics) {
                MobileStructuredTextView(
                    preview: structured, rawText: displayBody, metrics: metrics, hasTitle: title != nil
                )
            }
        case let .link(link, shape):
            framed(title: title, showsTitleOnFace: showsTitleOnFace, metrics: metrics) {
                MobileSmartLinkView(
                    display: link, shape: shape, metrics: metrics, hasTitle: title != nil, pageTitle: pageTitle
                )
            }
        case let .code(code):
            framed(title: title, showsTitleOnFace: showsTitleOnFace, metrics: metrics) {
                MobileCodeSpecimenView(specimen: code, metrics: metrics, hasTitle: title != nil)
            }
        case .file:
            framed(title: title, showsTitleOnFace: showsTitleOnFace, metrics: metrics) {
                quickInsertFileBody(displayBody, metrics: metrics)
            }
        case .text, .covered, .shownSecret, .shownSecretPicture, .linkPicture:
            framed(title: title, showsTitleOnFace: showsTitleOnFace, metrics: metrics) {
                plainOrSnippetBody(title: title, metrics: metrics, contentDirection: contentDirection)
            }
        }
    }

    @ViewBuilder
    private func plainOrSnippetBody(
        title: String?,
        metrics: CardMetrics,
        contentDirection: LayoutDirection?
    )
    -> some View {
        if entry.expandsOnInsert, !TemplateExpander.fillsWithoutAsking(entry.text) {
            MobileSnippetSpecimenView(rawText: entry.text, metrics: metrics, hasTitle: title != nil)
        } else {
            let source = plainBodySource()
            let hasNewline = source.raw.contains(where: \.isNewline)
            let paragraphs = hasNewline
                ? CardBodyText.paragraphs(source.raw, isSnippet: source.isSnippet, accent: accent)
                : []
            let usesParagraphs = paragraphs.count > 1 && !metrics.isSearchCompact
            let singleText = usesParagraphs
                ? AttributedString()
                : (paragraphs.count == 1
                    ? paragraphs[0]
                    : CardBodyText.make(source.raw, isSnippet: source.isSnippet, accent: accent))
            PlainTextBody(
                text: singleText,
                paragraphs: paragraphs,
                isCode: false,
                metrics: metrics,
                hasTitle: title != nil,
                contentDirection: contentDirection
            )
        }
    }

    private func quickInsertFileBody(_ text: String, metrics: CardMetrics) -> some View {
        let summary = FileClip.summary(of: text)
        return HStack(alignment: .top, spacing: 8) {
            FileSpecimenIcon(
                kind: Self.specimenIconKind(from: FileClip.visualKind(forText: text)),
                size: metrics.isShortCard ? .widget : .compact
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(metrics.isShortCard ? 1 : 2)
                if !summary.subtitle.isEmpty, !metrics.isShortCard {
                    Text(summary.subtitle)
                        .font(.caption)
                        .pestoQuiet()
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    public static func specimenIconKind(from visual: FileVisualKind) -> FileSpecimenIcon.Kind {
        switch visual {
        case .folder:
            return .folder
        case let .stack(count):
            return .stack(count: count)
        case let .single(family, label, variant):
            let mappedFamily = FileSpecimenIcon.Family(rawValue: family.rawValue) ?? .generic
            let mappedVariant = FileSpecimenIcon.MotifVariant(rawValue: variant.rawValue) ?? .standard
            return .single(family: mappedFamily, extensionLabel: label, variant: mappedVariant)
        }
    }

    private func framed(
        title: String?,
        showsTitleOnFace: Bool,
        metrics: CardMetrics,
        @ViewBuilder _ content: () -> some View
    )
    -> some View {
        VStack(alignment: .leading, spacing: metrics.effectiveFootGap) {
            VStack(alignment: .leading, spacing: metrics.effectiveTitleGap) {
                if let title {
                    Text(title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary.opacity(0.95))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                content()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
            footLine(showsTitleOnFace: showsTitleOnFace)
        }
        .padding(.vertical, metrics.verticalInset)
        .padding(.horizontal, metrics.cardInset)
    }

    private func pictureBody(fit: PictureFit, title: String?, showsTitleOnFace: Bool) -> some View {
        ZStack(alignment: .bottom) {
            if let picture {
                if fit.fills {
                    Color.clear
                        .overlay(alignment: fit == .fillFromTop ? .top : .center) {
                            pictureContent(for: picture)
                        }
                        .clipped()
                } else {
                    let aspect = Double(picture.size.width / max(picture.size.height, 1))
                    let band: CGFloat = title == nil ? 28 : 48
                    let pixels = picture.size
                    ZStack {
                        switch PictureBackdrop.decide(hasTransparency: entry.pictureSignals?.hasTransparency == true) {
                        case .blurredCopy:
                            // A tiny copy stretched smooth (`KeyboardThumbnails`), not a live blur on every frame.
                            Color.clear
                                .overlay {
                                    Image(uiImage: backdrop ?? picture).resizable().interpolation(.high)
                                        .scaledToFill()
                                }
                                .clipped()
                                .overlay(Color.black.opacity(colorScheme == .dark ? 0.35 : 0.1))
                        case .cardGround:
                            surface
                        }
                        let placement = PictureFrameLayout { size in
                            PictureFrame.fitted(aspectRatio: aspect, in: size, footerBand: band, pixelSize: pixels)
                        }
                        placement {
                            pictureContent(for: picture)
                        }
                    }
                }
            } else {
                Color.secondary.opacity(0.10)
            }
            VStack(alignment: .leading, spacing: 4) {
                if let title {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(surface.opacity(PictureScrim.pillOpacity), in: .capsule)
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5))
                        .padding(.trailing, copyMark == .none ? 0 : 24)
                }
                footLine(onPicture: true, showsTitleOnFace: showsTitleOnFace)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
        }
        .overlay(alignment: .topTrailing) {
            if copyMark != .none { copyMarkView.opacity(copyMark == .shown ? 1 : 0) }
        }
    }

    /// A mark, not a button: the whole card copies, and `KeyboardClipKey` speaks it as its hint.
    private var copyMarkView: some View {
        Image(systemName: "doc.on.doc")
            .scaledFont(size: 10, weight: .semibold, maxScale: 1.2)
            .foregroundStyle(.primary)
            .frame(width: 20, height: 20)
            .background(surface.opacity(reduceTransparency ? 1 : PictureScrim.pillOpacity), in: .circle)
            .overlay(Circle().strokeBorder(
                Color.primary.opacity(contrast == .increased ? 0.32 : 0.14),
                lineWidth: contrast == .increased ? 1 : 0.5
            ))
            .padding(.top, 6)
            .padding(.trailing, 8)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func pictureContent(for image: UIImage) -> some View {
        if let animatedGIF {
            StreamingGIFView(data: animatedGIF)
        } else {
            Image(uiImage: image).resizable().scaledToFill()
        }
    }

    private func footLine(onPicture: Bool = false, ink: Color? = nil, showsTitleOnFace: Bool) -> some View {
        let age = CardAge.text(interval: Date.now.timeIntervalSince(entry.date))
        let symbol: String? = entry.sourceIsThisDevice
            ? CardFootLineView.device.symbol
            : (entry.fromAnotherDevice ? "laptopcomputer" : nil)
        let cleanTitle = entry.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let footTitle = (showsTitleOnFace || cleanTitle?.isEmpty != false) ? nil : cleanTitle
        let texts = CardMetaLine.candidates(
            .init(title: footTitle, source: entry.source, age: age, showsTitleOnFace: showsTitleOnFace)
        )
        let showsPin = CardMetaLine.showsPin(
            isPinned: entry.section == .pinned, isSnippet: entry.expandsOnInsert, hasShortcut: false
        )
        let trailingSymbol: String? = entry.expandsOnInsert
            ? "curlybraces"
            : (entry.hasRecognizedText ? "text.viewfinder" : nil)
        return CardFootLineView(
            line: CardFootLine(symbol: symbol, texts: texts),
            isPinned: showsPin,
            onPicture: onPicture,
            ink: ink,
            showsGIF: entry.isAnimated,
            trailingSymbol: trailingSymbol,
            appIcon: appIcon.flatMap { AppIconImages.image(for: entry.sourceBundleID, data: $0) }
        )
    }

    /// The direction a card's text reads in: its first strong letter decides, so a Hebrew clip reads right to left on
    /// an English keyboard and an English clip reads left to right on a Hebrew keyboard.
    public static func layoutDirection(for text: String) -> LayoutDirection? {
        switch TextDirection.natural(of: text) {
        case .leftToRight: .leftToRight
        case .rightToLeft: .rightToLeft
        case nil: nil
        }
    }
}
