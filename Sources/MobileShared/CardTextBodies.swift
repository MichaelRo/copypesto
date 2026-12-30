// SPDX-License-Identifier: MIT
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif
import SwiftUI

/// A card's words, with a snippet's names in the accent (ADR 0016).
public enum CardBodyText {
    public static func make(_ text: String, isSnippet: Bool, accent: Color) -> AttributedString {
        let shown = CardPreviewText.display(text)
        guard isSnippet else { return AttributedString(CardPreviewText.withBreakOpportunities(shown)) }
        return styledSnippet(shown, accent: accent)
    }

    public static func paragraphs(_ text: String, isSnippet: Bool, accent: Color) -> [AttributedString] {
        let source = isSnippet ? SnippetCardText.withoutCutToken(text) : text
        let parts = CardPreviewText.paragraphs(source)
        guard isSnippet else { return parts.map { AttributedString(CardPreviewText.withBreakOpportunities($0)) } }
        return parts.map { styledSnippet($0, accent: accent) }
    }

    public static func direction(for type: ClipboardType, text: String) -> LayoutDirection? {
        switch TextDirection.forClip(type: type, text: text) {
        case .leftToRight: .leftToRight
        case .rightToLeft: .rightToLeft
        case nil: nil
        }
    }

    private static func styledSnippet(_ text: String, accent: Color) -> AttributedString {
        var result = SnippetCardText.attributed(text)
        for run in result.runs where run.inlinePresentationIntent == .stronglyEmphasized {
            result[run.range].foregroundColor = accent
        }
        return result
    }
}

public struct PlainTextBody: View {
    public let text: AttributedString
    public var paragraphs: [AttributedString] = []
    public let isCode: Bool
    public let metrics: CardMetrics
    public var hasTitle = false
    public var contentDirection: LayoutDirection?

    @Environment(\.layoutDirection) private var environmentDirection

    public init(
        text: AttributedString,
        paragraphs: [AttributedString] = [],
        isCode: Bool,
        metrics: CardMetrics,
        hasTitle: Bool = false,
        contentDirection: LayoutDirection? = nil
    ) {
        self.text = text
        self.paragraphs = paragraphs
        self.isCode = isCode
        self.metrics = metrics
        self.hasTitle = hasTitle
        self.contentDirection = contentDirection
    }

    public var body: some View {
        let resolved = isCode ? .leftToRight : (contentDirection ?? environmentDirection)
        if text.characters.isEmpty, paragraphs.isEmpty {
            Image(systemName: "text.alignleft")
                .scaledFont(
                    size: metrics.isSearchCompact ? 15 : 20,
                    weight: .regular,
                    maxScale: CardMetrics.maxTextScale
                )
                .pestoQuiet()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .accessibilityHidden(true)
        } else if !isCode, paragraphs.count > 1, !metrics.isSearchCompact {
            ParagraphColumn(budget: metrics.bodyHeight(hasTitle: hasTitle), gap: CardLayout.paragraphGap) {
                ForEach(paragraphs.indices, id: \.self) { index in
                    if index > 0 { ParagraphColumn.gap(CardLayout.paragraphGap) }
                    Text(paragraphs[index])
                        .font(.callout)
                        .foregroundStyle(.primary.opacity(0.92))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .environment(\.layoutDirection, resolved)
        } else {
            Text(text)
                .font(isCode ? .footnote.monospaced() : .callout)
                .foregroundStyle(.primary.opacity(0.92))
                .multilineTextAlignment(.leading)
                .lineLimit(metrics.lines(isCode ? .footnote : .callout, hasTitle: hasTitle))
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .environment(\.layoutDirection, resolved)
        }
    }
}

public struct LargeTextBody: View {
    public let text: AttributedString
    public let points: Double
    public let metrics: CardMetrics
    public var contentDirection: LayoutDirection?

    @Environment(\.layoutDirection) private var environmentDirection

    public init(
        text: AttributedString,
        points: Double,
        metrics: CardMetrics,
        contentDirection: LayoutDirection? = nil
    ) {
        self.text = text
        self.points = points
        self.metrics = metrics
        self.contentDirection = contentDirection
    }

    public var body: some View {
        Text(text)
            .scaledFont(size: metrics.points(points), weight: .semibold, maxScale: CardMetrics.maxTextScale)
            .foregroundStyle(.primary.opacity(0.92))
            .multilineTextAlignment(.leading)
            .lineLimit(CardTreatment.maxLines(forPoints: points))
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .environment(\.layoutDirection, contentDirection ?? environmentDirection)
    }
}

public struct LinkBody: View {
    public let link: LinkDisplay
    public let metrics: CardMetrics
    public var hasTitle = false
    /// The link's own page title, a caption above the host (ADR 0015); the person's title is the kicker the frame
    /// draws.
    public var pageTitle: String?

    public init(
        link: LinkDisplay,
        metrics: CardMetrics,
        hasTitle: Bool = false,
        pageTitle: String? = nil
    ) {
        self.link = link
        self.metrics = metrics
        self.hasTitle = hasTitle
        self.pageTitle = pageTitle
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: metrics.isSearchCompact ? 2 : 4) {
            if let pageTitle {
                Text(pageTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary.opacity(0.9))
                    .lineLimit(hasTitle || metrics.isSearchCompact ? 1 : 2)
                    .truncationMode(.tail)
            }
            Text(link.host)
                .scaledFont(
                    size: metrics.points(LinkDisplay.hostPoints(forLength: link.host.count)),
                    weight: .semibold,
                    maxScale: CardMetrics.maxTextScale
                )
                .foregroundStyle(.primary.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(LinkDisplay.hostMinimumScale)
            if !link.rest.isEmpty, !(metrics.isSearchCompact && (hasTitle || pageTitle != nil)) {
                let used = pageTitle == nil ? 0 : 1
                let extraLines = metrics.isSearchCompact
                    ? 1 : max(1, max(hasTitle ? 2 : 3, metrics.lines(.caption1, hasTitle: hasTitle) - 1) - used)
                Text(link.rest)
                    .font(.caption)
                    .pestoQuiet()
                    .lineLimit(extraLines)
                    .truncationMode(.middle)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}
