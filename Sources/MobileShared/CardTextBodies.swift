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
