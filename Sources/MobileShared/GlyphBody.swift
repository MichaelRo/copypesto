// SPDX-License-Identifier: MIT
import SwiftUI

/// One emoji or symbol, drawn as large as the card allows.
public struct GlyphBody: View {
    public let text: String
    public let metrics: CardMetrics

    public init(text: String, metrics: CardMetrics) {
        self.text = text
        self.metrics = metrics
    }

    public var body: some View {
        Text(text)
            .scaledFont(size: metrics.points(64), weight: .regular, maxScale: CardMetrics.maxTextScale)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}
