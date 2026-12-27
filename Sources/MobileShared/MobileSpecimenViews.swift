// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// C1: Hero Emoji, Emoji Cluster (2–3), and Typographic Symbol Specimen for iOS, iPadOS, Keyboard, and AutoFill.
struct MobileGlyphSpecimenView: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let specimen: GlyphSpecimen
    let metrics: CardMetrics

    var body: some View {
        switch specimen {
        case let .emoji(text, count):
            let base: Double = if count == 1 {
                metrics.isSearchCompact ? 34 : 64
            } else {
                metrics.isSearchCompact ? 24 : (count == 2 ? 46 : 38)
            }
            Text(text)
                .scaledFont(size: metrics.points(base), maxScale: count == 1 ? 1.3 : 1.25)
                .minimumScaleFactor(0.45)
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

        case let .symbol(text, name):
            VStack(spacing: metrics.isSearchCompact ? 2 : 5) {
                Text(text)
                    .scaledFont(
                        size: metrics.points(metrics.isSearchCompact ? 26 : 44),
                        weight: .regular,
                        maxScale: 1.25
                    )
                    .foregroundStyle(.primary.opacity(0.92))
                    .minimumScaleFactor(0.45)
                    .lineLimit(1)
                if let name, !metrics.isSearchCompact {
                    Rectangle()
                        .fill(Color.primary.opacity(contrast == .increased ? 0.30 : 0.14))
                        .frame(width: 28, height: 0.5)
                    Text(name)
                        .scaledFont(size: 10.5, weight: .medium, maxScale: 1.15)
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }
}

/// C2: Editorial Headline Rhythm, monospaced technical tokens, IPv4/CIDR, UUID, and 2-line micro-notes on iOS.
struct MobileShortTextSpecimenView: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.dynamicTypeSize) private var typeSize
    let specimen: ShortTextSpecimen
    let metrics: CardMetrics
    var hasTitle = false

    var body: some View {
        switch specimen {
        case let .headline(text, points, tracking, isMonospaced):
            let resolved = CardBodyText.direction(for: .text, text: text)
            let effectiveTracking = (resolved ?? layoutDirection) == .rightToLeft ? 0 : tracking
            let weight: Font.Weight = points >= 20 || isMonospaced ? .semibold : .medium
            Text(CardPreviewText.withBreakOpportunities(text))
                .scaledFont(
                    size: metrics.points(points),
                    weight: weight,
                    design: isMonospaced ? .monospaced : .default,
                    maxScale: CardMetrics.maxTextScale
                )
                .tracking(effectiveTracking)
                .monospacedDigit()
                .foregroundStyle(.primary.opacity(0.92))
                .multilineTextAlignment(.leading)
                .lineLimit(metrics.isSearchCompact ? 2 : CardTreatment.maxLines(forPoints: points))
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .environment(\.layoutDirection, resolved ?? layoutDirection)

        case let .twoLineNote(headline, subhead):
            let resolved = CardBodyText.direction(for: .text, text: headline + " " + subhead)
            let headTracking: CGFloat = (resolved ?? layoutDirection) == .rightToLeft ? 0 : -0.2
            VStack(alignment: .leading, spacing: metrics.isSearchCompact ? 1 : 3) {
                Text(headline)
                    .scaledFont(size: metrics.points(17), weight: .semibold, maxScale: 1.25)
                    .tracking(headTracking)
                    .foregroundStyle(.primary.opacity(0.94))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .truncationMode(.tail)
                Text(subhead)
                    .scaledFont(size: metrics.points(13), weight: .regular, maxScale: 1.25)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(metrics.isSearchCompact ? 1 : 2)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .environment(\.layoutDirection, resolved ?? layoutDirection)

        case let .ipAddress(address, suffix):
            VStack(alignment: .leading, spacing: metrics.isSearchCompact ? 1 : 3) {
                if !metrics.isSearchCompact {
                    HStack(spacing: 4) {
                        Image(systemName: "network")
                            .scaledFont(size: 10, weight: .semibold, maxScale: 1.15)
                            .foregroundStyle(accent)
                        Text(suffix?.hasPrefix("/") == true ? "CIDR" : "IPv4")
                            .scaledFont(size: 10, weight: .semibold, maxScale: 1.15)
                            .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(address)
                        .scaledFont(size: metrics.points(16), weight: .semibold, design: .monospaced, maxScale: 1.2)
                        .monospacedDigit()
                        .foregroundStyle(.primary.opacity(0.94))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                    if let suffix {
                        Text(suffix)
                            .scaledFont(
                                size: metrics.points(12),
                                weight: .semibold,
                                design: .monospaced,
                                maxScale: 1.15
                            )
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
            .environment(\.layoutDirection, .leftToRight)

        case let .uuid(prefix, rest):
            VStack(alignment: .leading, spacing: metrics.isSearchCompact ? 1 : 3) {
                if !metrics.isSearchCompact {
                    HStack(spacing: 4) {
                        Image(systemName: "number")
                            .scaledFont(size: 10, weight: .semibold, maxScale: 1.15)
                            .foregroundStyle(accent)
                        Text("UUID")
                            .scaledFont(size: 10, weight: .semibold, maxScale: 1.15)
                            .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    }
                }
                Text(uuidAttributed(prefix: prefix, rest: rest))
                    .monospacedDigit()
                    .lineLimit(metrics.isSearchCompact ? 2 : 3)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func uuidAttributed(prefix: String, rest: String) -> AttributedString {
        let size = MobileCardSpecimenPalette.dynamicPoints(max(10, metrics.points(12.5)), for: typeSize, maxScale: 1.3)
        var head = AttributedString(prefix)
        head.font = .system(size: size, weight: .semibold, design: .monospaced)
        head.foregroundColor = Color.primary.opacity(0.94)
        var tail = AttributedString(CardPreviewText.withBreakOpportunities(rest))
        tail.font = .system(size: size, weight: .regular, design: .monospaced)
        tail.foregroundColor = Color.primary.opacity(contrast == .increased ? 0.88 : 0.62)
        head.append(tail)
        return head
    }
}

/// C3: Quiet Editorial Structure for Markdown headings, checklists, bullets, and quotes on iOS.
struct MobileStructuredTextView: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.dynamicTypeSize) private var typeSize
    let preview: StructuredTextPreview
    let rawText: String
    let metrics: CardMetrics
    var hasTitle = false

    var body: some View {
        let direction = CardBodyText.direction(for: .text, text: rawText)
        let maxBlocks = metrics.isSearchCompact ? 2 : 6
        VStack(alignment: .leading, spacing: metrics.isSearchCompact ? 2 : 3.5) {
            ForEach(Array(preview.blocks.prefix(maxBlocks).enumerated()), id: \.offset) { _, block in
                blockRow(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .environment(\.layoutDirection, direction ?? layoutDirection)
    }

    @ViewBuilder
    private func blockRow(_ block: StructuredTextPreview.Block) -> some View {
        switch block {
        case let .heading(level, spans):
            Text(styledSpans(spans, baseSize: metrics.points(level == 1 ? 13.5 : 13), weight: .semibold))
                .foregroundStyle(.primary.opacity(0.95))
                .lineLimit(1)
                .truncationMode(.tail)
        case let .checklist(checked, spans):
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .scaledFont(size: 10, weight: .semibold, maxScale: 1.2)
                    .foregroundStyle(checked ? accent : AdaptiveContrast.quiet(contrast))
                Text(styledSpans(spans, baseSize: metrics.points(12.5), weight: .regular))
                    .foregroundStyle(checked ? AnyShapeStyle(AdaptiveContrast.quiet(contrast)) :
                        AnyShapeStyle(.primary.opacity(0.90)))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        case let .bullet(marker, spans):
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(marker)
                    .scaledFont(size: metrics.points(11.5), weight: .semibold, maxScale: 1.2)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                Text(styledSpans(spans, baseSize: metrics.points(12.5), weight: .regular))
                    .foregroundStyle(.primary.opacity(0.90))
                    .lineLimit(metrics.isSearchCompact ? 1 : 2)
                    .truncationMode(.tail)
            }
        case let .quote(spans):
            HStack(alignment: .center, spacing: 6) {
                Capsule()
                    .fill(accent.opacity(0.55))
                    .frame(width: 2)
                Text(styledSpans(spans, baseSize: metrics.points(12.5), weight: .regular))
                    .italic()
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(metrics.isSearchCompact ? 1 : 2)
                    .truncationMode(.tail)
            }
            .fixedSize(horizontal: false, vertical: true)
        case let .paragraph(spans):
            Text(styledSpans(spans, baseSize: metrics.points(12.5), weight: .regular))
                .foregroundStyle(.primary.opacity(0.90))
                .lineLimit(metrics.isSearchCompact ? 1 : 2)
                .truncationMode(.tail)
        }
    }

    private func styledSpans(
        _ spans: [StructuredTextPreview.InlineSpan],
        baseSize: CGFloat,
        weight: Font.Weight
    )
    -> AttributedString {
        let clamped = MobileCardSpecimenPalette.dynamicPoints(max(10, baseSize), for: typeSize, maxScale: 1.35)
        var result = AttributedString()
        for span in spans {
            switch span {
            case let .plain(text):
                var part = AttributedString(text)
                part.font = .system(size: clamped, weight: weight)
                result.append(part)
            case let .bold(text):
                var part = AttributedString(text)
                part.font = .system(size: clamped, weight: .semibold)
                result.append(part)
            case let .code(text):
                var part = AttributedString(" \(text) ")
                part.font = .system(size: max(10, clamped - 1), weight: .medium, design: .monospaced)
                part.backgroundColor = Color.primary.opacity(0.08)
                result.append(part)
            }
        }
        return result
    }
}

/// Pass 2: Quiet Swiss editorial mini-table for TSV/CSV/pipe spreadsheet copies on iOS.
struct MobileTabularView: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let table: TabularSpecimen
    let metrics: CardMetrics

    var body: some View {
        let rowFont = max(10, metrics.points(11.5))
        let headerFont = max(10, metrics.points(10.5))
        let maxRows = metrics.isSearchCompact ? 2 : 4
        let isTruncated = table.isTruncated
            || table.totalRows > (min(table.rows.count, maxRows) + (table.headers == nil ? 0 : 1))
            || table.totalColumns > table.numericColumns.count

        VStack(alignment: .leading, spacing: metrics.isSearchCompact ? 2 : 3) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: metrics.isSearchCompact ? 2 : 3) {
                if let headers = table.headers {
                    rowLine(cells: headers, fontSize: headerFont, weight: .semibold, isHeader: true)
                    Rectangle()
                        .fill(Color.primary.opacity(contrast == .increased ? 0.30 : 0.16))
                        .frame(height: 0.5)
                        .gridCellUnsizedAxes(.horizontal)
                }
                ForEach(Array(table.rows.prefix(maxRows).enumerated()), id: \.offset) { idx, row in
                    if idx > 0 {
                        Rectangle()
                            .fill(Color.primary.opacity(contrast == .increased ? 0.18 : 0.07))
                            .frame(height: 0.5)
                            .gridCellUnsizedAxes(.horizontal)
                    }
                    rowLine(cells: row, fontSize: rowFont, weight: .regular, isHeader: false)
                }
            }
            if isTruncated, !metrics.isSearchCompact {
                let rowSuffix = table.isTruncated ? "+" : ""
                Text("\(table.totalRows)\(rowSuffix) \u{00D7} \(table.totalColumns)")
                    .scaledFont(size: 10, weight: .medium, design: .monospaced, maxScale: 1.15)
                    .monospacedDigit()
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func rowLine(cells: [String], fontSize: CGFloat, weight: Font.Weight, isHeader: Bool) -> some View {
        GridRow {
            ForEach(Array(cells.enumerated()), id: \.offset) { col, cell in
                let isNumeric = col < table.numericColumns.count && table.numericColumns[col]
                Text(cell)
                    .scaledFont(size: fontSize, weight: weight, maxScale: 1.3)
                    .monospacedDigit()
                    .foregroundStyle(
                        isHeader
                            ? AnyShapeStyle(AdaptiveContrast.quiet(contrast))
                            : AnyShapeStyle(Color.primary.opacity(0.90))
                    )
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: col == 0 ? .infinity : nil, alignment: isNumeric ? .trailing : .leading)
                    .gridColumnAlignment(isNumeric ? .trailing : .leading)
            }
        }
    }
}
