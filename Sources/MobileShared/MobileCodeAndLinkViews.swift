// SPDX-License-Identifier: MIT
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif
import SwiftUI

/// C4: Semantic Lenses (JSON, HTTP/curl, CLI, Diff, Error Trace, 3-Tone Syntax) for iOS/iPadOS/Keyboard/AutoFill.
public struct MobileCodeSpecimenView: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    public let specimen: CodeCardSpecimen
    public let metrics: CardMetrics
    public var hasTitle = false

    public init(specimen: CodeCardSpecimen, metrics: CardMetrics, hasTitle: Bool = false) {
        self.specimen = specimen
        self.metrics = metrics
        self.hasTitle = hasTitle
    }

    public var body: some View {
        Group {
            switch specimen {
            case let .jsonObject(pairs, totalKeys):
                jsonObjectBody(pairs: pairs, totalKeys: totalKeys)
            case let .jsonArray(items, totalCount):
                jsonArrayBody(items: items, totalCount: totalCount)
            case let .httpRequest(method, host, path, summary):
                httpRequestBody(method: method, host: host, path: path, summary: summary)
            case let .cli(commands):
                cliBody(commands: commands)
            case let .diff(lines):
                diffBody(lines: lines)
            case let .errorTrace(headline, frames):
                errorTraceBody(headline: headline, frames: frames)
            case let .highlighted(lines):
                highlightedBody(lines: lines)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func jsonObjectBody(pairs: [CodeCardSpecimen.JSONPair], totalKeys: Int) -> some View {
        let size = max(10, metrics.points(11.5))
        let spacing: CGFloat = metrics.isShortCard ? 1.5 : 3
        let rowHeight = MobileCardSpecimenPalette.dynamicPoints(size, for: typeSize, maxScale: 1.4) * 1.35 + spacing
        let eyebrowReserve: CGFloat = metrics.isShortCard ? 0 : 17
        let maxPairs = min(8, metrics.rowBudget(rowHeight: rowHeight, reserve: eyebrowReserve, hasTitle: hasTitle))
        let visible = Array(pairs.prefix(maxPairs))
        let overflowLabel = totalKeys > visible.count ? "JSON \u{00B7} \(totalKeys) keys" : "JSON"
        return VStack(alignment: .leading, spacing: metrics.isShortCard ? 1.5 : 4) {
            if !metrics.isShortCard {
                jsonEyebrow(sigil: "{}", label: overflowLabel)
            }
            VStack(alignment: .leading, spacing: spacing) {
                ForEach(Array(visible.enumerated()), id: \.offset) { _, pair in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(pair.key)
                            .scaledFont(size: size, weight: .medium, design: .monospaced, maxScale: 1.4)
                            .foregroundStyle(accent)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        Text(pair.value)
                            .scaledFont(size: size, weight: .regular, design: .monospaced, maxScale: 1.4)
                            .monospacedDigit()
                            .foregroundStyle(.primary.opacity(0.90))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
        }
        .clipped()
    }

    private func jsonArrayBody(items: [String], totalCount: Int) -> some View {
        let size = max(10, metrics.points(11.5))
        let spacing: CGFloat = metrics.isShortCard ? 1.5 : 3
        let rowHeight = MobileCardSpecimenPalette.dynamicPoints(size, for: typeSize, maxScale: 1.4) * 1.35 + spacing
        let eyebrowReserve: CGFloat = metrics.isShortCard ? 0 : 17
        let maxItems = min(8, metrics.rowBudget(rowHeight: rowHeight, reserve: eyebrowReserve, hasTitle: hasTitle))
        let visible = Array(items.prefix(maxItems))
        let overflowLabel = totalCount > visible.count ? "JSON \u{00B7} \(totalCount) values" : "JSON"
        return VStack(alignment: .leading, spacing: metrics.isShortCard ? 1.5 : 4) {
            if !metrics.isShortCard {
                jsonEyebrow(sigil: "[]", label: overflowLabel)
            }
            VStack(alignment: .leading, spacing: spacing) {
                ForEach(Array(visible.enumerated()), id: \.offset) { idx, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(idx)")
                            .scaledFont(size: 10, weight: .medium, design: .monospaced, maxScale: 1.2)
                            .monospacedDigit()
                            .foregroundStyle(AdaptiveContrast.quiet(contrast))
                            .frame(minWidth: 12, alignment: .trailing)
                        Text(item)
                            .scaledFont(size: size, weight: .regular, design: .monospaced, maxScale: 1.4)
                            .monospacedDigit()
                            .foregroundStyle(.primary.opacity(0.90))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
        }
        .clipped()
    }

    private func jsonEyebrow(sigil: String, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(sigil)
                .scaledFont(size: 10, weight: .bold, design: .monospaced, maxScale: 1.2)
                .foregroundStyle(accent)
                .fixedSize()
                .accessibilityHidden(true)
            Text(label)
                .scaledFont(size: 10, weight: .semibold, maxScale: 1.2)
                .monospacedDigit()
                .foregroundStyle(AdaptiveContrast.quiet(contrast))
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private func httpRequestBody(method: String, host: String, path: String?, summary: String?) -> some View {
        let isDark = colorScheme == .dark
        let methodColor = MobileCardSpecimenPalette.httpMethodColor(for: method, accent: accent, dark: isDark)
        return VStack(alignment: .leading, spacing: metrics.isShortCard ? 2 : 3) {
            HStack(spacing: 5) {
                Text(method)
                    .scaledFont(size: 10, weight: .bold, design: .monospaced, maxScale: 1.15)
                    .foregroundStyle(methodColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(methodColor.opacity(isDark ? 0.18 : 0.12), in: RoundedRectangle(cornerRadius: 4))
                    .fixedSize(horizontal: true, vertical: false)
                if let summary, !metrics.isShortCard {
                    Text(summary)
                        .scaledFont(size: 10, weight: .medium, maxScale: 1.15)
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Text(host)
                .scaledFont(
                    size: max(10, metrics.points(13.5)),
                    weight: .semibold,
                    design: .monospaced,
                    maxScale: 1.45
                )
                .foregroundStyle(.primary.opacity(0.94))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .truncationMode(.middle)
            if let path {
                Text(path)
                    .scaledFont(
                        size: max(10, metrics.points(11.5)),
                        weight: .regular,
                        design: .monospaced,
                        maxScale: 1.4
                    )
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(metrics.isShortCard ? 1 : 2)
                    .truncationMode(.middle)
            }
        }
    }

    private func cliBody(commands: [CodeCardSpecimen.CLICommand]) -> some View {
        let size = max(10, metrics.points(12))
        let spacing: CGFloat = metrics.isShortCard ? 2 : 4
        let rowHeight = MobileCardSpecimenPalette.dynamicPoints(size, for: typeSize, maxScale: 1.4) * 1.35 + spacing
        let maxCmds = min(6, metrics.rowBudget(rowHeight: rowHeight))
        let singleCmdLines = max(1, min(6, metrics.rowBudget(rowHeight: rowHeight)))
        return VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(commands.prefix(maxCmds).enumerated()), id: \.offset) { _, cmd in
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\u{276F}")
                        .scaledFont(size: size, weight: .semibold, design: .monospaced, maxScale: 1.4)
                        .foregroundStyle(accent)
                    Text(cliAttributed(cmd, size: size))
                        .lineLimit(metrics.isShortCard ? 1 : (commands.count == 1 ? singleCmdLines : 2))
                        .truncationMode(.tail)
                }
            }
        }
        .clipped()
    }

    private func cliAttributed(_ cmd: CodeCardSpecimen.CLICommand, size: CGFloat) -> AttributedString {
        let scaled = MobileCardSpecimenPalette.dynamicPoints(size, for: typeSize, maxScale: 1.4)
        var out = AttributedString(cmd.binary)
        out.font = .system(size: scaled, weight: .semibold, design: .monospaced)
        out.foregroundColor = Color.primary.opacity(0.94)
        if !cmd.arguments.isEmpty {
            var args = AttributedString(" " + cmd.arguments)
            args.font = .system(size: scaled, weight: .regular, design: .monospaced)
            args.foregroundColor = Color.primary.opacity(contrast == .increased ? 0.90 : 0.72)
            out.append(args)
        }
        return out
    }

    private func diffBody(lines: [CodeCardSpecimen.DiffLine]) -> some View {
        let size = max(10, metrics.points(11))
        let isDark = colorScheme == .dark
        let added = MobileCardSpecimenPalette.diffAdded(dark: isDark)
        let removed = MobileCardSpecimenPalette.diffRemoved(dark: isDark)
        let rowHeight = MobileCardSpecimenPalette.dynamicPoints(size, for: typeSize, maxScale: 1.4) * 1.35 + 4
        let maxLines = min(10, metrics.rowBudget(rowHeight: rowHeight))
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(lines.prefix(maxLines).enumerated()), id: \.offset) { _, line in
                HStack(spacing: 4) {
                    Capsule()
                        .fill(diffColor(line.kind, added: added, removed: removed, isBar: true))
                        .frame(width: 2)
                    if let prefix = diffPrefix(line.kind) {
                        Text(prefix)
                            .scaledFont(size: size, weight: .semibold, design: .monospaced, maxScale: 1.4)
                            .foregroundStyle(diffColor(line.kind, added: added, removed: removed, isBar: false))
                    }
                    Text(line.text)
                        .scaledFont(size: size, weight: .regular, design: .monospaced, maxScale: 1.4)
                        .foregroundStyle(diffColor(line.kind, added: added, removed: removed, isBar: false))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 1)
                .padding(.horizontal, 2)
                .background(
                    diffWash(line.kind, added: added, removed: removed, dark: isDark),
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

    private func diffColor(_ kind: CodeCardSpecimen.DiffKind, added: Color, removed: Color, isBar: Bool) -> Color {
        switch kind {
        case .added: return added
        case .removed: return removed
        case .hunk:
            if isBar { return accent.opacity(0.5) }
            return AdaptiveContrast.quiet(contrast)
        case .context:
            if isBar { return .clear }
            return Color.primary.opacity(0.84)
        }
    }

    private func diffWash(_ kind: CodeCardSpecimen.DiffKind, added: Color, removed: Color, dark: Bool) -> Color {
        let alpha = dark ? 0.10 : 0.07
        switch kind {
        case .added: return added.opacity(alpha)
        case .removed: return removed.opacity(alpha)
        default: return .clear
        }
    }

    private func errorTraceBody(headline: String, frames: [String]) -> some View {
        let errColor = MobileCardSpecimenPalette.diffRemoved(dark: colorScheme == .dark)
        let frameSize = max(10, metrics.points(10.5))
        let frameRow = MobileCardSpecimenPalette.dynamicPoints(frameSize, for: typeSize, maxScale: 1.4) * 1.35 + 3
        let headlineReserve = MobileCardSpecimenPalette.dynamicPoints(
            max(10, metrics.points(11.5)), for: typeSize, maxScale: 1.4
        ) * 2.6 + 6
        let maxFrames = min(6, metrics.rowBudget(rowHeight: frameRow, reserve: headlineReserve))
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .top, spacing: 6) {
                Capsule().fill(errColor).frame(width: 2)
                Text(headline)
                    .scaledFont(
                        size: max(10, metrics.points(11.5)),
                        weight: .semibold,
                        design: .monospaced,
                        maxScale: 1.4
                    )
                    .foregroundStyle(errColor)
                    .lineLimit(metrics.isShortCard ? 1 : 2)
                    .truncationMode(.tail)
            }
            .fixedSize(horizontal: false, vertical: true)
            if !metrics.isShortCard {
                ForEach(Array(frames.prefix(maxFrames).enumerated()), id: \.offset) { _, frame in
                    Text(frame)
                        .scaledFont(size: frameSize, design: .monospaced, maxScale: 1.4)
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .clipped()
    }

    /// Soft-wraps 1–2 line code clips across `maxLines` so single-line SQL queries and Swift functions fill the card
    /// cleanly without horizontal truncation while multi-line blocks preserve 1-line-per-row scanning (M9).
    public static func perLineLimit(lineCount: Int, maxLines: Int) -> Int {
        switch lineCount {
        case ...1: max(1, maxLines)
        case 2: max(1, maxLines / 2)
        default: 1
        }
    }

    private func highlightedBody(lines: [[CodeCardSpecimen.SyntaxSpan]]) -> some View {
        let size = max(10, metrics.points(11.5))
        let isDark = colorScheme == .dark
        let inc = contrast == .increased
        let rowHeight = MobileCardSpecimenPalette.dynamicPoints(size, for: typeSize, maxScale: 1.4) * 1.35 + 2
        let maxLines = min(10, metrics.rowBudget(rowHeight: rowHeight))
        let lineLimit = Self.perLineLimit(lineCount: lines.count, maxLines: maxLines)
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(lines.prefix(maxLines).enumerated()), id: \.offset) { _, line in
                Text(codeLine(line, size: size, dark: isDark, increaseContrast: inc))
                    .lineLimit(lineLimit)
                    .truncationMode(.tail)
            }
        }
        .clipped()
    }

    private func codeLine(
        _ line: [CodeCardSpecimen.SyntaxSpan], size: CGFloat, dark: Bool, increaseContrast: Bool
    )
    -> AttributedString {
        if line.isEmpty { return AttributedString(" ") }
        let scaled = MobileCardSpecimenPalette.dynamicPoints(size, for: typeSize, maxScale: 1.4)
        var out = AttributedString()
        for span in line {
            var part = AttributedString(span.text)
            part.font = .system(size: scaled, weight: span.tone == .keyword ? .medium : .regular, design: .monospaced)
            part.foregroundColor = MobileCardSpecimenPalette.syntaxColor(
                for: span.tone, accent: accent, dark: dark, increaseContrast: increaseContrast
            )
            out.append(part)
        }
        return out
    }
}

/// C5: Zero-network deterministic smart link anatomy on iOS/iPadOS/Keyboard/AutoFill (always keeps destination host).
public struct MobileSmartLinkView: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorSchemeContrast) private var contrast
    public let display: LinkDisplay
    public let shape: LinkShape
    public let metrics: CardMetrics
    public var hasTitle = false
    public var pageTitle: String?

    public init(
        display: LinkDisplay,
        shape: LinkShape,
        metrics: CardMetrics,
        hasTitle: Bool = false,
        pageTitle: String? = nil
    ) {
        self.display = display
        self.shape = shape
        self.metrics = metrics
        self.hasTitle = hasTitle
        self.pageTitle = pageTitle
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: metrics.isShortCard ? 2 : 3) {
            if let pageTitle {
                Text(pageTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary.opacity(0.9))
                    .lineLimit(hasTitle || metrics.isShortCard ? 1 : 2)
                    .truncationMode(.tail)
            }
            switch shape {
            case let .repository(_, owner, repo, detail):
                repositoryBody(owner: owner, repo: repo, detail: detail)
            case let .localhost(host, port, path):
                localhostBody(host: host, port: port, path: path)
            case let .mapPlace(provider, place):
                eyebrowRow(symbol: "map", label: provider)
                Text(place)
                    .scaledFont(size: metrics.points(15.5), weight: .semibold, maxScale: 1.4)
                    .foregroundStyle(.primary.opacity(0.94))
                    .lineLimit(metrics.isShortCard ? 1 : 2)
            case let .meeting(provider, host, roomCode):
                eyebrowRow(symbol: "video", label: provider)
                Text(roomCode)
                    .scaledFont(size: metrics.points(15), weight: .semibold, design: .monospaced, maxScale: 1.4)
                    .monospacedDigit()
                    .foregroundStyle(.primary.opacity(0.94))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if !metrics.isShortCard { hostCaption(host) }
            case let .mediaLink(provider, host, detail, itemHint):
                HStack(spacing: 4) {
                    eyebrowRow(symbol: shape.symbolName, label: provider)
                    if let detail {
                        Text(detail)
                            .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                            .foregroundStyle(accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(accent.opacity(0.12), in: Capsule())
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                if let itemHint {
                    Text(itemHint)
                        .scaledFont(
                            size: metrics.points(14),
                            weight: .semibold,
                            design: itemHint.hasPrefix("@") ? .default : .monospaced,
                            maxScale: 1.4
                        )
                        .foregroundStyle(.primary.opacity(0.94))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    if !metrics.isShortCard { hostCaption(host) }
                } else {
                    Text(host)
                        .scaledFont(size: metrics.points(15), weight: .semibold, maxScale: 1.4)
                        .foregroundStyle(.primary.opacity(0.94))
                        .lineLimit(1)
                }
            case let .slackLink(workspace, channelID, detail, messageTimestamp):
                HStack(spacing: 4) {
                    eyebrowRow(symbol: shape.symbolName, label: "Slack")
                    if let detail {
                        Text(detail)
                            .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                            .foregroundStyle(accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(accent.opacity(0.12), in: Capsule())
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                if let messageTimestamp {
                    let formatted = Date(timeIntervalSince1970: messageTimestamp)
                        .formatted(.dateTime.month(.abbreviated).day().hour().minute())
                    Text(formatted)
                        .scaledFont(size: metrics.points(14), weight: .semibold, maxScale: 1.4)
                        .monospacedDigit()
                        .foregroundStyle(.primary.opacity(0.94))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    if !metrics.isShortCard {
                        let caption = [workspace, channelID].compactMap(\.self).joined(separator: " \u{00B7} ")
                        hostCaption(caption)
                    }
                } else if let channelID {
                    Text(channelID)
                        .scaledFont(size: metrics.points(14), weight: .semibold, design: .monospaced, maxScale: 1.4)
                        .foregroundStyle(.primary.opacity(0.94))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    if !metrics.isShortCard { hostCaption(workspace) }
                } else {
                    Text(workspace)
                        .scaledFont(size: metrics.points(15), weight: .semibold, maxScale: 1.4)
                        .foregroundStyle(.primary.opacity(0.94))
                        .lineLimit(1)
                }
            case let .workspaceDoc(provider, title, breadcrumb):
                let eyebrow = [provider, breadcrumb].compactMap(\.self).joined(separator: " \u{00B7} ")
                eyebrowRow(symbol: "doc.text", label: eyebrow)
                Text(title ?? display.host)
                    .scaledFont(size: metrics.points(15), weight: .semibold, maxScale: 1.4)
                    .foregroundStyle(.primary.opacity(0.94))
                    .lineLimit(metrics.isShortCard ? 1 : 2)
            case let .breadcrumb(host, segments):
                Text(host)
                    .scaledFont(
                        size: metrics.points(LinkDisplay.hostPoints(forLength: host.count)),
                        weight: .semibold, maxScale: CardMetrics.maxTextScale
                    )
                    .foregroundStyle(.primary.opacity(0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(LinkDisplay.hostMinimumScale)
                if !segments.isEmpty, !(metrics.isShortCard && (hasTitle || pageTitle != nil)) {
                    Text(segments.joined(separator: " \u{203A} "))
                        .font(.caption)
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        .lineLimit(metrics.isShortCard ? 1 : 2)
                        .truncationMode(.middle)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func repositoryBody(owner: String, repo: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            eyebrowRow(symbol: shape.symbolName, label: "\(owner) /")
            Text(repo)
                .scaledFont(size: metrics.points(16), weight: .semibold, maxScale: 1.4)
                .foregroundStyle(.primary.opacity(0.94))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
            if let detail, !metrics.isShortCard {
                HStack(spacing: 6) {
                    Text(detail)
                        .scaledFont(size: 10.5, weight: .semibold, design: .monospaced, maxScale: 1.15)
                        .foregroundStyle(accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accent.opacity(0.12), in: Capsule())
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    hostCaption(display.host)
                }
            } else if !metrics.isShortCard {
                hostCaption(display.host)
            }
        }
    }

    private func localhostBody(host: String, port: String?, path: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "terminal")
                    .scaledFont(size: 10.5, weight: .semibold, maxScale: 1.15)
                    .foregroundStyle(accent)
                Text(host)
                    .scaledFont(size: metrics.points(15.5), weight: .semibold, design: .monospaced, maxScale: 1.4)
                    .foregroundStyle(.primary.opacity(0.94))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if let port {
                    Text(":\(port)")
                        .scaledFont(size: metrics.points(13), weight: .semibold, design: .monospaced, maxScale: 1.15)
                        .foregroundStyle(accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            if let path, !metrics.isShortCard {
                Text(path)
                    .scaledFont(size: metrics.points(11), design: .monospaced, maxScale: 1.15)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
        }
    }

    private func eyebrowRow(symbol: String, label: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .scaledFont(size: 10, weight: .semibold, maxScale: 1.15)
                .foregroundStyle(accent)
            Text(label)
                .scaledFont(size: 10.5, weight: .medium, maxScale: 1.15)
                .foregroundStyle(AdaptiveContrast.quiet(contrast))
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private func hostCaption(_ host: String) -> some View {
        Text(host)
            .scaledFont(size: 10.5, weight: .medium, maxScale: 1.15)
            .foregroundStyle(AdaptiveContrast.quiet(contrast))
            .lineLimit(1)
            .truncationMode(.tail)
    }
}
