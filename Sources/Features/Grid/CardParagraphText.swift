// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The body of a text or code card: its paragraphs, with a dotted gap for each blank line, inside the card's text
/// budget.
struct CardParagraphText: View {
    let paragraphs: [AttributedString]
    let fontSize: CGFloat
    let design: Font.Design
    let budget: CGFloat
    var contentDirection: LayoutDirection?

    @Environment(\.layoutDirection) private var environmentDirection

    var body: some View {
        let resolved = contentDirection ?? environmentDirection
        ParagraphColumn(budget: budget, gap: CardLayout.paragraphGap) {
            ForEach(paragraphs.indices, id: \.self) { index in
                if index > 0 { ParagraphColumn.gap(CardLayout.paragraphGap) }
                Text(paragraphs[index])
                    // Text size capped: fills a fixed-size card.
                        .scaledFont(size: fontSize, design: design, maxScale: 1.3)
                        .lineSpacing(2)
                        .foregroundStyle(.primary.opacity(0.92))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .environment(\.layoutDirection, resolved)
        // No `.clipped()`: on a Layout it renders the text white in a light appearance (`CardParagraphTextTests`). What
        // the layout leaves unplaced is outside the card, whose own clip shape cuts it.
    }
}
