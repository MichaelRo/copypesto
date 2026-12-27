// SPDX-License-Identifier: MIT
import SwiftUI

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
