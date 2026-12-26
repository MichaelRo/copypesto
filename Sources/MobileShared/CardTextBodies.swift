// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// A card's words, with a snippet's names in the accent (ADR 0016).
enum CardBodyText {
    static func make(_ text: String, isSnippet: Bool, accent: Color) -> AttributedString {
        let shown = CardPreviewText.display(text)
        guard isSnippet else { return AttributedString(shown) }
        var result = SnippetCardText.attributed(shown)
        for run in result.runs where run.inlinePresentationIntent == .stronglyEmphasized {
            result[run.range].foregroundColor = accent
        }
        return result
    }
}

struct PlainTextBody: View {
    let text: AttributedString
    let isCode: Bool
    let metrics: CardMetrics
    var hasTitle = false

    var body: some View {
        if text.characters.isEmpty {
            Image(systemName: "text.alignleft")
                .scaledFont(
                    size: metrics.isSearchCompact ? 15 : 20,
                    weight: .regular,
                    maxScale: CardMetrics.maxTextScale
                )
                .pestoQuiet()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .accessibilityHidden(true)
        } else {
            Text(text)
                .font(isCode ? .footnote.monospaced() : .callout)
                .foregroundStyle(.primary.opacity(0.92))
                .lineLimit(metrics.lines(isCode ? .footnote : .callout, hasTitle: hasTitle))
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

/// One emoji or symbol, drawn as large as the card allows.
struct GlyphBody: View {
    let text: String
    let metrics: CardMetrics

    var body: some View {
        Text(text)
            .scaledFont(size: metrics.points(64), weight: .regular, maxScale: CardMetrics.maxTextScale)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

struct LargeTextBody: View {
    let text: AttributedString
    let points: Double
    let metrics: CardMetrics

    var body: some View {
        Text(text)
            .scaledFont(size: metrics.points(points), weight: .semibold, maxScale: CardMetrics.maxTextScale)
            .foregroundStyle(.primary.opacity(0.92))
            .lineLimit(CardTreatment.maxLines(forPoints: points))
            .minimumScaleFactor(0.75)
    }
}

struct LinkBody: View {
    let link: LinkDisplay
    let metrics: CardMetrics
    var hasTitle = false
    /// The link's own page title, a caption above the host (ADR 0015); the person's title is the kicker the frame
    /// draws.
    var pageTitle: String?

    var body: some View {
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
    }
}
