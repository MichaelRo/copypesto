// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// The hover card: the clip itself, more than the card has room for. The whole text (rendered when it is Markdown,
/// highlighted when it is code), a link's title and address, a picture larger, a file's paths, a colour as a swatch,
/// then one line of facts. It has one button, Copy Text on a picture that read some text (ADR 0009); every other action
/// lives in the card's context menu, where it works on the whole clip. A card that scrolls or has the button takes the
/// pointer; the rest let it through (`HoverCardHost`). A secret shows only facts.
struct CardDetailPopover: View {
    let clip: HoverClip
    var collectionName: String?
    var revealedText: String?
    var highlighted: AttributedString?
    var onScrollsChange: ((Bool) -> Void)?
    /// Copies the whole text of a picture; nil when the picture does not offer it.
    var onCopyRecognizedText: (() async -> Bool)?
    var pictureImage: NSImage?
    var pictureIsAnimated = false
    var linkImage: NSImage?
    var linkImageIsAnimated = false
    @State private var textSize: CGSize?
    @State private var scrollEnds = ScrollEnds()
    @State private var ocrTextSize: CGSize?
    @State private var ocrScrollEnds = ScrollEnds()
    @ScaledMetric(relativeTo: .caption) private var snippetTokenFontSize: CGFloat = 11.5
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.pestoAccent) private var accent
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.layoutDirection) private var layoutDirection

    /// Text and code scroll past this, so a long clip cannot make the card cover the screen.
    private static let previewMaxHeight: CGFloat = 180
    private static let recognizedTextMaxHeight: CGFloat = 140
    static let width: CGFloat = 320
    private static let contentWidth: CGFloat = width - 32
    private static let cornerRadius: CGFloat = 16

    private var shownText: (text: String, wasCut: Bool) {
        isSensitive ? (clip.preview, false) : DetailPopoverContent.shown(revealedText ?? clip.text)
    }

    private var isSensitive: Bool {
        clip.sensitivity != nil && revealedText == nil
    }

    private var trimmedCustomTitle: String? {
        guard !isSensitive,
              let raw = clip.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        return DisplayTextSanitizer.stripBidiOverrides(raw)
    }

    private var bodyKind: DetailPopoverContent.Body {
        DetailPopoverContent.body(type: clip.type, isSensitive: isSensitive, text: shownText.text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleRow
            content
            noteRow
            footer
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(width: Self.width, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
            shape.fill(Color.opaqueSurface.opacity(0.95)).adaptiveMaterialBackground(in: shape)
        }
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(.primary.opacity(contrast == .increased ? 0.4 : 0.14), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.cardDetailPopover)
    }

    @ViewBuilder
    private var content: some View {
        let shown = shownText
        let kind = DetailPopoverContent.body(type: clip.type, isSensitive: isSensitive, text: shown.text)
        switch kind {
        case .text:
            let direction = resolvedDirection(for: shown.text)
            if clip.isTemplate {
                scrolling(text: shown.text, direction: direction) {
                    Text(snippetAttributedText).scaledFont(size: 12).lineSpacing(2)
                }
            } else {
                scrolling(text: shown.text, direction: direction) { Text(shown.text).scaledFont(size: 12) }
            }
        case .markdown:
            let direction = resolvedDirection(for: shown.text)
            if clip.isTemplate {
                scrolling(text: shown.text, direction: direction) {
                    Text(snippetAttributedText).scaledFont(size: 12).lineSpacing(2)
                }
            } else if let attributed = renderedMarkdown {
                scrolling(text: shown.text, direction: direction) {
                    Text(attributed).scaledFont(size: 12).lineSpacing(3)
                }
            } else {
                scrolling(text: shown.text, direction: direction) { Text(shown.text).scaledFont(size: 12) }
            }
        case .code:
            scrolling(text: shown.text, wraps: false, direction: .leftToRight) {
                Text(highlighted ?? AttributedString(shown.text))
            }
        case .link:
            linkBody
        case .picture:
            pictureBody
        case .files:
            filesBody
        case .color:
            colorBody
        case .metadataOnly:
            Label("Hidden on the shelf. Show reveals it.", systemImage: "lock")
                .scaledFont(size: 12)
        }
    }

    private func resolvedDirection(for text: String) -> LayoutDirection {
        switch TextDirection.natural(of: text) {
        case .rightToLeft: .rightToLeft
        case .leftToRight: .leftToRight
        case nil: layoutDirection
        }
    }

    /// Short wrapped text fits well below `previewMaxHeight`, so skip `NSScrollView`, double geometry passes, and
    /// CoreAnimation mask compositing altogether.
    private static func fitsWithoutScroll(_ text: String, wraps: Bool) -> Bool {
        guard wraps, text.utf8.count <= 140 else { return false }
        var newlines = 0
        for byte in text.utf8 where byte == 10 {
            newlines += 1
            if newlines > 3 { return false }
        }
        return true
    }

    /// The card is as tall as the text up to the cap, then the text scrolls inside it, fading at each edge it continues
    /// past. Code does not wrap, so it can scroll sideways too. A scroll view on its own takes the whole cap, so the
    /// text reports its size and the scroll view is given the smaller of that and the cap.
    @ViewBuilder
    private func scrolling(
        text rawText: String,
        wraps: Bool = true,
        direction: LayoutDirection = .leftToRight,
        @ViewBuilder _ text: @escaping () -> some View
    )
    -> some View {
        if Self.fitsWithoutScroll(rawText, wraps: wraps) {
            text()
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: Self.contentWidth, alignment: .leading)
                .environment(\.layoutDirection, direction)
        } else {
            let size = textSize ?? CGSize(width: 0, height: Self.previewMaxHeight)
            let scrollsDown = size.height > Self.previewMaxHeight + 0.5
            let scrollsAcross = !wraps && size.width > Self.contentWidth + 0.5
            ScrollView(wraps ? [.vertical] : [.horizontal, .vertical]) {
                text()
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: !wraps, vertical: true)
                    .frame(minWidth: Self.contentWidth, alignment: .leading)
                    .environment(\.layoutDirection, direction)
                    .onGeometryChange(for: CGSize.self, of: { $0.size }, action: { measured in
                        textSize = measured
                        onScrollsChange?(
                            measured.height > Self.previewMaxHeight + 0.5
                                || (!wraps && measured.width > Self.contentWidth + 0.5)
                        )
                    })
            }
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(
                for: ScrollEnds.self, of: { ScrollEnds($0) }, action: { _, ends in scrollEnds = ends }
            )
            .frame(height: min(size.height, Self.previewMaxHeight))
            .modifier(ConditionalEdgeFade(axis: .vertical, active: scrollsDown && !scrollEnds.atBottom))
            .modifier(ConditionalEdgeFade(axis: .horizontal, active: scrollsAcross && !scrollEnds.atTrailing))
        }
    }

    private var linkBody: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let img = linkImage {
                if linkImageIsAnimated {
                    let aspect = (img.size.width > 0 && img.size.height > 0) ? img.size.width / img.size.height : nil
                    AnimatedImageView(
                        image: img,
                        animates: !Motion.reduceMotion,
                        contentMode: .scaleProportionallyUpOrDown,
                        aspectFit: true
                    )
                    .aspectRatio(aspect, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: Self.previewMaxHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: Self.previewMaxHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
            if let custom = trimmedCustomTitle {
                Text(custom).scaledFont(size: 12, weight: .semibold).foregroundStyle(factsStyle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let title = clip.ogTitle {
                Text(DisplayTextSanitizer.stripBidiOverrides(title))
                    .scaledFont(size: 13, weight: .semibold).fixedSize(horizontal: false, vertical: true)
            }
            if let site = clip.ogSiteName {
                Text(DisplayTextSanitizer.stripBidiOverrides(site)).scaledFont(size: 12).foregroundStyle(factsStyle)
            }
            Text(shownText.text)
                .scaledFont(size: 11, design: .monospaced)
                .foregroundStyle(factsStyle)
                .lineLimit(5)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var pictureBody: some View {
        let entry = ThumbnailCache.shared.entry(for: clip.id, byteSize: clip.byteSize)
        let image = entry?.image ?? pictureImage
        let isAnimated = entry?.isAnimated ?? pictureIsAnimated
        return VStack(alignment: .leading, spacing: 8) {
            if let image {
                if isAnimated {
                    let aspect = (image.size.width > 0 && image.size.height > 0)
                        ? image.size.width / image.size.height : nil
                    AnimatedImageView(
                        image: image,
                        animates: !Motion.reduceMotion,
                        contentMode: .scaleProportionallyUpOrDown,
                        aspectFit: true
                    )
                    .aspectRatio(aspect, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: Self.previewMaxHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: Self.previewMaxHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
            let rawRecognized = (clip.recognizedText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let shownRecognized = DetailPopoverContent.shown(rawRecognized)
            let inPicture = shownRecognized.text
            if !inPicture.isEmpty {
                let ocrWidth = Self.contentWidth - 20
                let measured = ocrTextSize ?? CGSize(width: ocrWidth, height: Self.recognizedTextMaxHeight)
                let scrollsDown = measured.height > Self.recognizedTextMaxHeight + 0.5
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 8) {
                        Text("Text in the picture").scaledFont(size: 11, weight: .semibold).foregroundStyle(factsStyle)
                        Spacer(minLength: 0)
                        if let copy = onCopyRecognizedText {
                            HoverCardCopyButton(quiet: factsStyle, copy: copy)
                        }
                    }
                    let ocrDirection = resolvedDirection(for: inPicture)
                    ScrollView(.vertical) {
                        Text(inPicture)
                            .scaledFont(size: 12)
                            .multilineTextAlignment(.leading)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minWidth: ocrWidth, alignment: .leading)
                            .environment(\.layoutDirection, ocrDirection)
                            .onGeometryChange(for: CGSize.self, of: { $0.size }, action: { size in
                                ocrTextSize = size
                                onScrollsChange?(size.height > Self.recognizedTextMaxHeight + 0.5)
                            })
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .onScrollGeometryChange(
                        for: ScrollEnds.self, of: { ScrollEnds($0) }, action: { _, ends in ocrScrollEnds = ends }
                    )
                    .frame(height: min(measured.height, Self.recognizedTextMaxHeight))
                    .modifier(ConditionalEdgeFade(axis: .vertical, active: scrollsDown && !ocrScrollEnds.atBottom))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    private var filesBody: some View {
        let urls = FileClip.urls(from: clip.mediaPreview)
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(urls.prefix(6).enumerated()), id: \.offset) { _, url in
                HStack(spacing: 8) {
                    FileSpecimenIcon(
                        kind: FileCardBody.specimenKind(from: FileClip.visualKind(for: url)),
                        size: .widget
                    )
                    VStack(alignment: .leading, spacing: 1) {
                        Text(DisplayTextSanitizer.stripBidiOverrides(url.lastPathComponent))
                            .scaledFont(size: 12, weight: .medium).lineLimit(1)
                        Text(DisplayTextSanitizer.stripBidiOverrides(url.deletingLastPathComponent().path))
                            .scaledFont(size: 11)
                            .foregroundStyle(factsStyle)
                            .lineLimit(1)
                            .truncationMode(.head)
                    }
                }
            }
            if urls.count > 6 {
                Text("and \(urls.count - 6) more").scaledFont(size: 11).foregroundStyle(factsStyle)
            }
        }
    }

    private var colorBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(ColorStringDetector.detectWholeColor(in: clip.preview) ?? .purple.opacity(0.5))
                .frame(height: 56)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.primary.opacity(0.14)))
            Text(clip.preview).scaledFont(size: 13, weight: .semibold, design: .monospaced)
        }
    }

    private var renderedMarkdown: AttributedString? {
        try? AttributedString(
            markdown: shownText.text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )
    }

    /// Formats a snippet's placeholders cleanly using `SnippetPreview.pieces` so the hover card shows readable field
    /// pills instead of raw `{{input:...}}` syntax.
    private var snippetAttributedText: AttributedString {
        var result = AttributedString()
        for piece in SnippetPreview.pieces(from: shownText.text, clipboardProvider: { "" }) {
            switch piece {
            case let .text(string):
                result.append(AttributedString(string))
            case let .field(label, _, kind):
                let name = label.isEmpty ? String(localized: "question") : label
                var token = AttributedString(" \(name) ")
                token.font = .system(size: snippetTokenFontSize, weight: .semibold)
                token.foregroundColor = kind == .context ? factsStyle : accent
                token.backgroundColor = kind == .context ? Color.primary.opacity(0.08) : accent.opacity(0.14)
                result.append(token)
            case let .optionalStart(label):
                var marker = AttributedString("[\(label): ")
                marker.foregroundColor = factsStyle
                result.append(marker)
            case .optionalEnd:
                var marker = AttributedString("]")
                marker.foregroundColor = factsStyle
                result.append(marker)
            case .caret:
                var bar = AttributedString("|")
                bar.foregroundColor = accent
                result.append(bar)
            }
        }
        return result
    }

    // MARK: - Title, note and footer

    @ViewBuilder
    private var titleRow: some View {
        if clip.type != .url, let title = trimmedCustomTitle {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private var noteRow: some View {
        if !isSensitive, let note = clip.userNote, !note.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("Note").scaledFont(size: 11, weight: .semibold).foregroundStyle(factsStyle)
                Text(DisplayTextSanitizer.stripBidiOverrides(note)).scaledFont(size: 12).lineLimit(2)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(.top, 8)
        }
    }

    /// Muted but readable on the card over any wallpaper: 4.5:1 or better, which `.secondary` is not on cream.
    private var factsStyle: Color {
        Color.primary.opacity(contrast == .increased ? 1 : 0.78)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            Text(DetailFactsText.line(
                DetailFactsText.facts(
                    for: clip,
                    collectionName: collectionName,
                    shownText: shownText.text,
                    wasCut: shownText.wasCut,
                    isRevealed: revealedText != nil
                ),
                calendar: calendar,
                locale: locale
            ))
            .scaledFont(size: 11)
            .foregroundStyle(factsStyle)
            .fixedSize(horizontal: false, vertical: true)
            if let slot = clip.pinnedHotkeyIndex {
                HStack(spacing: 6) {
                    Keycap(symbol: "⌃\(slot)", size: .compact)
                    Text("pastes this clip from anywhere").scaledFont(size: 11).foregroundStyle(factsStyle)
                }
            }
        }
        .padding(.top, 10)
    }
}

/// Whether a scroll view has reached the end of its content, so the fade that says "more" can go.
struct ScrollEnds: Equatable {
    var atBottom = true
    var atTrailing = true

    init() {}

    init(_ geometry: ScrollGeometry) {
        atBottom = geometry.contentOffset.y + geometry.containerSize.height >= geometry.contentSize.height - 1
        atTrailing = geometry.contentOffset.x + geometry.containerSize.width >= geometry.contentSize.width - 1
    }
}

private struct ConditionalEdgeFade: ViewModifier {
    let axis: Axis
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.mask(alignment: axis == .vertical ? .bottom : .trailing) {
                LinearGradient(
                    stops: [.init(color: .black, location: 0.88), .init(color: .clear, location: 1)],
                    startPoint: axis == .vertical ? .top : .leading,
                    endPoint: axis == .vertical ? .bottom : .trailing
                )
            }
        } else {
            content
        }
    }
}
