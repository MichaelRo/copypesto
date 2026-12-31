// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// C4: Semantic Lenses (JSON Key-Value Table, `❯` CLI, Unified Diff, Error-First Stack Trace) and calm 3-tone
/// theme-harmonized syntax highlighting for code & structured data cards.
struct CodeSpecimenView: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    let specimen: CodeCardSpecimen
    let cardDimensions: CGSize
    let hasTitle: Bool

    private func scaled(_ base: CGFloat) -> CGFloat {
        CardTextScale.size(base, cardWidth: cardDimensions.width)
    }

    var body: some View {
        let budget = CardLayout.textBlockHeight(for: cardDimensions, hasTitle: hasTitle)
        let rowHeight = max(10, scaled(11.5)) * 1.42
        let maxRows = max(2, Int(budget / rowHeight))
        let jsonRowHeight = max(11, scaled(11.5) * 1.15) * 1.38 + 3
        let jsonMaxRows = max(2, Int((budget - 20) / jsonRowHeight))
        Group {
            switch specimen {
            case let .jsonObject(pairs, totalKeys):
                jsonObjectBody(pairs: pairs, totalKeys: totalKeys, maxRows: jsonMaxRows)
            case let .jsonArray(items, totalCount):
                jsonArrayBody(items: items, totalCount: totalCount, maxRows: jsonMaxRows)
            case let .httpRequest(method, host, path, metaSummary):
                httpRequestBody(method: method, host: host, path: path, metaSummary: metaSummary)
            case let .cli(commands):
                cliBody(commands: commands, maxRows: maxRows)
            case let .diff(lines):
                diffBody(lines: lines, maxRows: maxRows)
            case let .errorTrace(headline, frames):
                errorTraceBody(headline: headline, frames: frames, maxRows: maxRows)
            case let .highlighted(lines):
                highlightedBody(lines: lines, maxRows: maxRows)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: budget, alignment: .topLeading)
        .clipped()
        .environment(\.layoutDirection, .leftToRight)
    }

    private func jsonObjectBody(pairs: [CodeCardSpecimen.JSONPair], totalKeys: Int, maxRows: Int) -> some View {
        let size = max(10, scaled(11.5))
        let visible = Array(pairs.prefix(maxRows))
        let overflowLabel = totalKeys > visible.count ? "JSON \u{00B7} \(totalKeys) keys" : "JSON"
        return VStack(alignment: .leading, spacing: 4) {
            jsonEyebrow(sigil: "{}", label: overflowLabel)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(visible.enumerated()), id: \.offset) { _, pair in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(pair.key)
                            .scaledFont(size: size, weight: .medium, design: .monospaced, maxScale: 1.15)
                            .foregroundStyle(accent)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        Text(pair.value)
                            .scaledFont(size: size, weight: .regular, design: .monospaced, maxScale: 1.15)
                            .monospacedDigit()
                            .foregroundStyle(.primary.opacity(0.90))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
        }
    }

    private func jsonArrayBody(items: [String], totalCount: Int, maxRows: Int) -> some View {
        let size = max(10, scaled(11.5))
        let visible = Array(items.prefix(maxRows))
        let overflowLabel = totalCount > visible.count ? "JSON \u{00B7} \(totalCount) values" : "JSON"
        return VStack(alignment: .leading, spacing: 4) {
            jsonEyebrow(sigil: "[]", label: overflowLabel)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(visible.enumerated()), id: \.offset) { idx, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(idx)")
                            .scaledFont(size: 10, weight: .medium, design: .monospaced, maxScale: 1.1)
                            .monospacedDigit()
                            .foregroundStyle(AdaptiveContrast.quiet(contrast))
                            .frame(minWidth: 12, alignment: .trailing)
                        Text(item)
                            .scaledFont(size: size, weight: .regular, design: .monospaced, maxScale: 1.15)
                            .monospacedDigit()
                            .foregroundStyle(.primary.opacity(0.90))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
        }
    }

    private func jsonEyebrow(sigil: String, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(sigil)
                .scaledFont(size: 10, weight: .bold, design: .monospaced, maxScale: 1.15)
                .foregroundStyle(accent)
                .fixedSize()
                .accessibilityHidden(true)
            Text(label)
                .scaledFont(size: 10, weight: .semibold, maxScale: 1.15)
                .monospacedDigit()
                .foregroundStyle(AdaptiveContrast.quiet(contrast))
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private func httpRequestBody(method: String, host: String, path: String?, metaSummary: String?) -> some View {
        let isDark = colorScheme == .dark
        let methodColor = CardSpecimenPalette.httpMethodColor(for: method, accent: accent, dark: isDark)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(method)
                    .scaledFont(size: 10, weight: .bold, design: .monospaced, maxScale: 1.1)
                    .foregroundStyle(methodColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(methodColor.opacity(isDark ? 0.18 : 0.12), in: RoundedRectangle(cornerRadius: 4))
                    .fixedSize(horizontal: true, vertical: false)
                if let metaSummary {
                    Text(metaSummary)
                        .scaledFont(size: 10, weight: .medium, maxScale: 1.1)
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Text(host)
                .scaledFont(size: max(10, scaled(13.5)), weight: .semibold, design: .monospaced, maxScale: 1.1)
                .foregroundStyle(.primary.opacity(0.94))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .truncationMode(.middle)
            if let path {
                Text(path)
                    .scaledFont(size: max(10, scaled(11.5)), weight: .regular, design: .monospaced, maxScale: 1.1)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
        }
    }

    private func cliBody(commands: [CodeCardSpecimen.CLICommand], maxRows: Int) -> some View {
        let size = max(10, scaled(12))
        let limit = max(2, min(maxRows, 6))
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(commands.prefix(limit).enumerated()), id: \.offset) { _, cmd in
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\u{276F}")
                        .scaledFont(size: size, weight: .semibold, design: .monospaced, maxScale: 1.15)
                        .foregroundStyle(accent)
                    Text(cliAttributed(cmd, size: size))
                        .lineLimit(commands.count == 1 ? min(maxRows, 5) : 2)
                        .truncationMode(.tail)
                }
            }
        }
    }

    private func cliAttributed(_ command: CodeCardSpecimen.CLICommand, size: CGFloat) -> AttributedString {
        var out = AttributedString(command.binary)
        out.font = .system(size: size, weight: .semibold, design: .monospaced)
        out.foregroundColor = Color.primary.opacity(0.94)
        if !command.arguments.isEmpty {
            var args = AttributedString(" " + command.arguments)
            args.font = .system(size: size, weight: .regular, design: .monospaced)
            args.foregroundColor = Color.primary.opacity(contrast == .increased ? 0.90 : 0.72)
            out.append(args)
        }
        return out
    }

    private func diffBody(lines: [CodeCardSpecimen.DiffLine], maxRows: Int) -> some View {
        let size = max(10, scaled(11))
        let isDark = colorScheme == .dark
        let addedColor = CardSpecimenPalette.diffAdded(dark: isDark)
        let removedColor = CardSpecimenPalette.diffRemoved(dark: isDark)
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(lines.prefix(maxRows).enumerated()), id: \.offset) { _, line in
                HStack(spacing: 4) {
                    Capsule()
                        .fill(diffBarColor(line.kind, added: addedColor, removed: removedColor))
                        .frame(width: 2)
                    if let prefix = diffPrefix(line.kind) {
                        Text(prefix)
                            .scaledFont(size: size, weight: .semibold, design: .monospaced, maxScale: 1.15)
                            .foregroundStyle(diffTextColor(line.kind, added: addedColor, removed: removedColor))
                    }
                    Text(line.text)
                        .scaledFont(
                            size: size,
                            weight: line.kind == .hunk ? .medium : .regular,
                            design: .monospaced,
                            maxScale: 1.15
                        )
                        .foregroundStyle(diffTextColor(line.kind, added: addedColor, removed: removedColor))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 1)
                .padding(.horizontal, 2)
                .background(
                    diffWashColor(line.kind, added: addedColor, removed: removedColor, dark: isDark),
                    in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                )
            }
        }
    }

    private func diffPrefix(_ kind: CodeCardSpecimen.DiffKind) -> String? {
        switch kind {
        case .added: "+"
        case .removed: "\u{2212}"
        case .context: " "
        case .hunk: nil
        }
    }

    private func diffBarColor(_ kind: CodeCardSpecimen.DiffKind, added: Color, removed: Color) -> Color {
        switch kind {
        case .added: added
        case .removed: removed
        case .hunk: accent.opacity(0.5)
        case .context: Color.clear
        }
    }

    private func diffTextColor(_ kind: CodeCardSpecimen.DiffKind, added: Color, removed: Color) -> Color {
        switch kind {
        case .added: added
        case .removed: removed
        case .hunk: AdaptiveContrast.quiet(contrast)
        case .context: Color.primary.opacity(0.84)
        }
    }

    private func diffWashColor(_ kind: CodeCardSpecimen.DiffKind, added: Color, removed: Color, dark: Bool) -> Color {
        let alpha = dark ? 0.10 : 0.07
        switch kind {
        case .added: return added.opacity(alpha)
        case .removed: return removed.opacity(alpha)
        default: return .clear
        }
    }

    private func errorTraceBody(headline: String, frames: [String], maxRows: Int) -> some View {
        let isDark = colorScheme == .dark
        let errorColor = CardSpecimenPalette.diffRemoved(dark: isDark)
        let frameLimit = max(1, maxRows - 2)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 6) {
                Capsule()
                    .fill(errorColor)
                    .frame(width: 2)
                Text(headline)
                    .scaledFont(size: max(10, scaled(11.5)), weight: .semibold, design: .monospaced, maxScale: 1.15)
                    .foregroundStyle(errorColor)
                    .lineLimit(2)
                    .truncationMode(.tail)
            }
            .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(frames.prefix(frameLimit).enumerated()), id: \.offset) { _, frame in
                Text(frame)
                    .scaledFont(size: max(10, scaled(10.5)), weight: .regular, design: .monospaced, maxScale: 1.15)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    /// 1–2 line clips (single-line SQL queries, Swift signatures, shell one-liners) soft-wrap across the card
    /// instead of truncating on row 1 (M9).
    static func perLineLimit(lineCount: Int, maxRows: Int) -> Int {
        switch lineCount {
        case 1: max(2, maxRows)
        case 2: max(1, maxRows / 2)
        default: 1
        }
    }

    private func highlightedBody(lines: [[CodeCardSpecimen.SyntaxSpan]], maxRows: Int) -> some View {
        let size = max(10, scaled(11.5))
        let isDark = colorScheme == .dark
        let increaseContrast = contrast == .increased
        let lineLimit = Self.perLineLimit(lineCount: lines.count, maxRows: maxRows)
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(lines.prefix(maxRows).enumerated()), id: \.offset) { _, line in
                Text(attributedCodeLine(line, size: size, dark: isDark, increaseContrast: increaseContrast))
                    .lineLimit(lineLimit)
                    .truncationMode(.tail)
            }
        }
    }

    private func attributedCodeLine(
        _ line: [CodeCardSpecimen.SyntaxSpan],
        size: CGFloat,
        dark: Bool,
        increaseContrast: Bool
    )
    -> AttributedString {
        if line.isEmpty { return AttributedString(" ") }
        var attributed = AttributedString()
        for span in line {
            var part = AttributedString(span.text)
            part.font = .system(
                size: size,
                weight: span.tone == .keyword ? .medium : .regular,
                design: .monospaced
            )
            part.foregroundColor = CardSpecimenPalette.syntaxColor(
                for: span.tone,
                accent: accent,
                dark: dark,
                increaseContrast: increaseContrast
            )
            attributed.append(part)
        }
        return attributed
    }
}
