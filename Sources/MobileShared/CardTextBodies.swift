// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct PlainTextBody: View {
    let text: String
    let isCode: Bool
    let metrics: CardMetrics
    var hasTitle = false

    var body: some View {
        Text(CardPreviewText.display(text))
            .font(isCode ? .footnote.monospaced() : .callout)
            .foregroundStyle(.primary.opacity(0.92))
            .lineLimit(metrics.lines(isCode ? .footnote : .callout, hasTitle: hasTitle))
            .frame(maxWidth: .infinity, alignment: .topLeading)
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

    private var isCompact: Bool {
        metrics.height < 80
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 2 : 4) {
            Text(link.host)
                .scaledFont(
                    size: metrics.points(LinkDisplay.hostPoints(forLength: link.host.count)),
                    weight: .semibold,
                    maxScale: CardMetrics.maxTextScale
                )
                .foregroundStyle(.primary.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(LinkDisplay.hostMinimumScale)
            if !link.rest.isEmpty, !(isCompact && hasTitle) {
                let extraLines = isCompact ? 1 : max(hasTitle ? 2 : 3, metrics.lines(.caption1, hasTitle: hasTitle) - 1)
                Text(link.rest)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(extraLines)
                    .truncationMode(.middle)
            }
        }
    }
}
