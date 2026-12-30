// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// C2: Editorial Headline Rhythm, monospaced technical tokens (`v2.4.1`, `10.0.0.42/24`, UUIDs), and 2-line notes.
struct ShortTextSpecimenView: View {
    @Environment(\.pestoAccent) private var accent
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
            let effectiveTracking = (direction ?? layoutDirection) == .rightToLeft ? 0 : tracking
            Text(shownText)
                .scaledFont(
                    size: shown,
                    weight: weight,
                    design: isMonospaced ? .monospaced : .default,
                    maxScale: 1.0
                )
                .tracking(effectiveTracking)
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
            let headTracking: CGFloat = (direction ?? layoutDirection) == .rightToLeft ? 0 : -0.2
            VStack(alignment: .leading, spacing: 4) {
                Text(headline)
                    .scaledFont(size: headSize, weight: .semibold, maxScale: 1.05)
                    .tracking(headTracking)
                    .foregroundStyle(.primary.opacity(0.94))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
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

        case let .ipAddress(address, suffix):
            let ipLabel = suffix?.hasPrefix("/") == true ? "CIDR" : (address.contains(":") ? "IPv6" : "IPv4")
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "network")
                        .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                        .foregroundStyle(accent)
                    Text(ipLabel)
                        .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(address)
                        .scaledFont(size: scaled(16.5), weight: .semibold, design: .monospaced, maxScale: 1.05)
                        .monospacedDigit()
                        .foregroundStyle(.primary.opacity(0.94))
                        .lineLimit(1)
                        .minimumScaleFactor(0.68)
                    if let suffix {
                        Text(suffix)
                            .scaledFont(size: scaled(12.5), weight: .semibold, design: .monospaced, maxScale: 1.05)
                            .monospacedDigit()
                            .foregroundStyle(accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.top, hasTitle ? 0 : 4)
            .environment(\.layoutDirection, .leftToRight)

        case let .uuid(prefix, rest):
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "number")
                        .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                        .foregroundStyle(accent)
                    Text("UUID")
                        .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                }
                Text(uuidAttributed(prefix: prefix, rest: rest))
                    .monospacedDigit()
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.top, hasTitle ? 0 : 4)
            .environment(\.layoutDirection, .leftToRight)

        case let .appLink(appName, _, target, symbolName):
            technicalBlock(symbol: symbolName, label: appName, primary: target ?? appName, caption: nil, mono: false)

        case let .hostname(subdomain, domain):
            technicalBlock(
                symbol: "network",
                label: "Host",
                primary: subdomain ?? domain,
                caption: subdomain != nil ? domain : nil,
                mono: true
            )

        case let .filePath(basename, parent, isDirectory):
            technicalBlock(
                symbol: isDirectory ? "folder" : "doc.text",
                label: "Path",
                primary: basename,
                caption: parent,
                mono: true
            )

        case let .isoTimestamp(timestamp, original):
            let localText = Date(timeIntervalSince1970: timestamp)
                .formatted(.dateTime.month(.abbreviated).day().year().hour().minute())
            technicalBlock(symbol: "clock", label: "Timestamp", primary: localText, caption: original, mono: false)

        case let .cron(expression, summary):
            technicalBlock(
                symbol: "calendar.badge.clock", label: "Cron", primary: expression, caption: summary, mono: true
            )

        case let .checksum(algorithm, prefix, suffix):
            technicalBlock(
                symbol: "checkmark.seal",
                label: algorithm,
                primary: "\(prefix) \u{2026} \(suffix)",
                caption: nil,
                mono: true
            )
        }
    }

    private func technicalBlock(
        symbol: String, label: String, primary: String, caption: String?, mono: Bool
    )
    -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                    .foregroundStyle(accent)
                Text(label)
                    .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(1)
            }
            Text(primary)
                .scaledFont(
                    size: scaled(mono ? 14 : 15),
                    weight: .semibold,
                    design: mono ? .monospaced : .default,
                    maxScale: 1.05
                )
                .foregroundStyle(.primary.opacity(0.94))
                .lineLimit(caption == nil ? 2 : 1)
                .minimumScaleFactor(0.75)
                .truncationMode(.middle)
            if let caption {
                Text(caption)
                    .scaledFont(size: 11, weight: .regular, design: mono ? .monospaced : .default, maxScale: 1.1)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.top, hasTitle ? 0 : 4)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func uuidAttributed(prefix: String, rest: String) -> AttributedString {
        let size = max(10, scaled(13))
        var head = AttributedString(prefix)
        head.font = .system(size: size, weight: .semibold, design: .monospaced)
        head.foregroundColor = Color.primary.opacity(0.94)
        var tail = AttributedString(CardPreviewText.withBreakOpportunities(rest))
        tail.font = .system(size: size, weight: .regular, design: .monospaced)
        tail.foregroundColor = Color.primary.opacity(contrast == .increased ? 0.88 : 0.62)
        head.append(tail)
        return head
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
        let maxBlocks = max(3, CardLayout.textLineLimit(for: cardDimensions, hasTitle: hasTitle) - 1)
        let stack = VStack(alignment: .leading, spacing: 3.5) {
            ForEach(Array(preview.blocks.prefix(maxBlocks).enumerated()), id: \.offset) { _, block in
                blockRow(block)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: budget, alignment: .topLeading)
        .clipped()
        Group {
            if preview.blocks.count > maxBlocks {
                stack.mask {
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: 14)
                    }
                }
            } else {
                stack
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
