// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// C2: Editorial Headline Rhythm, monospaced technical tokens (`v2.4.1`, `PR-1842`), and 2-line micro-notes.
struct ShortTextSpecimenView: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.layoutDirection) private var layoutDirection
    let specimen: ShortTextSpecimen
    let cardDimensions: CGSize
    let hasTitle: Bool

    private func scaled(_ base: CGFloat) -> CGFloat {
        CardTextScale.size(base, cardWidth: cardDimensions.width)
    }

    var body: some View {
        switch specimen {
        case let .headline(text, points, tracking, isMonospaced):
            let shown = scaled(CGFloat(points))
            let weight: Font.Weight = points >= 20 || isMonospaced ? .semibold : .medium
            let spaceAboveCaps = Self.spaceAboveCaps(size: shown, weight: weight)
            let extra = hasTitle ? 0 : CardLayout.largeTextTopPadding(spaceAboveCaps: spaceAboveCaps)
            let lines = CardTreatment.largeTextLineLimit(
                points: Double(shown),
                heightBudget: Double(CardLayout.textHeightBudget(for: cardDimensions, hasTitle: hasTitle) - extra),
                maxLines: CardTreatment.maxLines(forPoints: points)
            )
            let shownText = CardPreviewText.withBreakOpportunities(text)
            let isSingleToken = !text.contains(where: \.isWhitespace)
            let direction = resolvedDirection(for: text)
            Text(shownText)
                .scaledFont(
                    size: shown,
                    weight: weight,
                    design: isMonospaced ? .monospaced : .default,
                    maxScale: 1.0
                )
                .tracking(tracking)
                .monospacedDigit()
                .foregroundStyle(.primary.opacity(0.92))
                .lineLimit(lines)
                .minimumScaleFactor(isSingleToken ? 0.78 : 0.90)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.top, extra)
                .environment(\.layoutDirection, direction ?? layoutDirection)

        case let .twoLineNote(headline, subhead):
            let headSize = scaled(17)
            let subSize = scaled(13)
            let direction = resolvedDirection(for: headline + " " + subhead)
            VStack(alignment: .leading, spacing: 4) {
                Text(headline)
                    .scaledFont(size: headSize, weight: .semibold, maxScale: 1.05)
                    .tracking(-0.2)
                    .foregroundStyle(.primary.opacity(0.94))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(subhead)
                    .scaledFont(size: subSize, weight: .regular, maxScale: 1.1)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(2)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.top, hasTitle ? 0 : 4)
            .environment(\.layoutDirection, direction ?? layoutDirection)
        }
    }

    private func resolvedDirection(for text: String) -> LayoutDirection? {
        switch TextDirection.forClip(type: .text, text: text) {
        case .leftToRight: .leftToRight
        case .rightToLeft: .rightToLeft
        case nil: nil
        }
    }

    private static func spaceAboveCaps(size: CGFloat, weight: Font.Weight) -> CGFloat {
        let nsWeight: NSFont.Weight = switch weight {
        case .semibold: .semibold
        case .medium: .medium
        default: .regular
        }
        let font = NSFont.systemFont(ofSize: size, weight: nsWeight)
        return max(0, font.ascender - font.capHeight)
    }
}

/// C3: Quiet Editorial Structure for Markdown headings, checklists, hanging-indent lists, quotes, and inline spans.
struct StructuredTextSpecimenView: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.layoutDirection) private var layoutDirection
    let preview: StructuredTextPreview
    let rawText: String
    let cardDimensions: CGSize
    let hasTitle: Bool

    private func scaled(_ base: CGFloat) -> CGFloat {
        CardTextScale.size(base, cardWidth: cardDimensions.width)
    }

    var body: some View {
        let budget = CardLayout.textBlockHeight(for: cardDimensions, hasTitle: hasTitle)
        let direction: LayoutDirection? = switch TextDirection.forClip(type: .text, text: rawText) {
        case .leftToRight: .leftToRight
        case .rightToLeft: .rightToLeft
        case nil: nil
        }
        VStack(alignment: .leading, spacing: 3.5) {
            ForEach(Array(preview.blocks.prefix(6).enumerated()), id: \.offset) { _, block in
                blockRow(block)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: budget, alignment: .topLeading)
        .mask {
            if preview.blocks.count >= 5 {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 14)
                }
            } else {
                Color.black
            }
        }
        .environment(\.layoutDirection, direction ?? layoutDirection)
    }

    @ViewBuilder
    private func blockRow(_ block: StructuredTextPreview.Block) -> some View {
        switch block {
        case let .heading(level, spans):
            Text(styledSpans(spans, baseSize: scaled(level == 1 ? 13.5 : 13), weight: .semibold))
                .foregroundStyle(.primary.opacity(0.95))
                .lineLimit(1)
                .truncationMode(.tail)
        case let .checklist(checked, spans):
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .scaledFont(size: 10, weight: .semibold, maxScale: 1.15)
                    .foregroundStyle(checked ? accent : AdaptiveContrast.quiet(contrast))
                Text(styledSpans(spans, baseSize: scaled(12.5), weight: .regular))
                    .foregroundStyle(checked ? AnyShapeStyle(AdaptiveContrast.quiet(contrast)) :
                        AnyShapeStyle(.primary.opacity(0.90)))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        case let .bullet(marker, spans):
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(marker)
                    .scaledFont(size: scaled(11.5), weight: .semibold, maxScale: 1.15)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                Text(styledSpans(spans, baseSize: scaled(12.5), weight: .regular))
                    .foregroundStyle(.primary.opacity(0.90))
                    .lineLimit(2)
                    .truncationMode(.tail)
            }
        case let .quote(spans):
            HStack(alignment: .center, spacing: 6) {
                Capsule()
                    .fill(accent.opacity(0.55))
                    .frame(width: 2)
                Text(styledSpans(spans, baseSize: scaled(12.5), weight: .regular))
                    .italic()
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(2)
                    .truncationMode(.tail)
            }
            .fixedSize(horizontal: false, vertical: true)
        case let .paragraph(spans):
            Text(styledSpans(spans, baseSize: scaled(12.5), weight: .regular))
                .foregroundStyle(.primary.opacity(0.90))
                .lineLimit(2)
                .truncationMode(.tail)
        }
    }

    private func styledSpans(
        _ spans: [StructuredTextPreview.InlineSpan],
        baseSize: CGFloat,
        weight: Font.Weight
    )
    -> AttributedString {
        var result = AttributedString()
        for span in spans {
            switch span {
            case let .plain(text):
                var part = AttributedString(text)
                part.font = .system(size: baseSize, weight: weight)
                result.append(part)
            case let .bold(text):
                var part = AttributedString(text)
                part.font = .system(size: baseSize, weight: .semibold)
                result.append(part)
            case let .code(text):
                var part = AttributedString(" \(text) ")
                part.font = .system(size: max(10, baseSize - 1), weight: .medium, design: .monospaced)
                part.backgroundColor = Color.primary.opacity(0.08)
                result.append(part)
            }
        }
        return result
    }
}
