// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct PlainTextBody: View {
    let text: String
    let isCode: Bool
    let metrics: CardMetrics
    var hasTitle = false

    var body: some View {
        let display = CardPreviewText.display(text)
        if display.isEmpty {
            Image(systemName: "text.alignleft")
                .scaledFont(
                    size: metrics.isSearchCompact ? 15 : 20,
                    weight: .regular,
                    maxScale: CardMetrics.maxTextScale
                )
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .accessibilityHidden(true)
        } else {
            Text(display)
                .font(isCode ? .footnote.monospaced() : .callout)
                .foregroundStyle(.primary.opacity(0.92))
                .lineLimit(metrics.lines(isCode ? .footnote : .callout, hasTitle: hasTitle))
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

struct LargeTextBody: View {
    let text: String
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
    /// The link's own page title, a caption above the host (ADR 0094); the person's title is the kicker the frame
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
                    .foregroundStyle(.secondary)
                    .lineLimit(extraLines)
                    .truncationMode(.middle)
            }
        }
    }
}
