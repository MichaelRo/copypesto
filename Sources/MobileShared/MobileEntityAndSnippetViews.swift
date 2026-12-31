// SPDX-License-Identifier: MIT
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif
import SwiftUI

/// C10: Calm deterministic entity specimens (Email, Tracking, Phone, Coordinates, Calendar Tile, Address) on iOS.
public struct MobileEntitySpecimenView: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.pestoAccentLabel) private var accentLabel
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.dynamicTypeSize) private var typeSize
    public let specimen: EntityCardSpecimen
    public let metrics: CardMetrics

    public init(specimen: EntityCardSpecimen, metrics: CardMetrics) {
        self.specimen = specimen
        self.metrics = metrics
    }

    public var body: some View {
        Group {
            switch specimen {
            case let .email(local, domain):
                VStack(alignment: .leading, spacing: 2) {
                    if !metrics.isShortCard { eyebrow(symbol: "envelope", label: "Email") }
                    Text(local)
                        .scaledFont(size: metrics.points(18), weight: .semibold, maxScale: 1.4)
                        .foregroundStyle(.primary.opacity(0.94))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text("@\(domain)")
                        .scaledFont(size: metrics.points(12), weight: .medium, maxScale: 1.4)
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .environment(\.layoutDirection, .leftToRight)

            case let .tracking(carrier, grouped, lastFour):
                VStack(alignment: .leading, spacing: metrics.isShortCard ? 2 : 4) {
                    if !metrics.isShortCard { eyebrow(symbol: "shippingbox", label: carrier) }
                    Text(trackingAttributed(grouped: grouped, lastFour: lastFour))
                        .monospacedDigit()
                        .lineLimit(2)
                        .truncationMode(.head)
                }
                .environment(\.layoutDirection, .leftToRight)

            case let .phone(prefix, body):
                VStack(alignment: .leading, spacing: metrics.isShortCard ? 1 : 3) {
                    if !metrics.isShortCard { eyebrow(symbol: "phone", label: "Phone") }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if let prefix {
                            Text(prefix)
                                .scaledFont(
                                    size: metrics.points(13.5),
                                    weight: .medium,
                                    design: .monospaced,
                                    maxScale: 1.15
                                )
                                .foregroundStyle(AdaptiveContrast.quiet(contrast))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        Text(body)
                            .scaledFont(
                                size: metrics.points(16.5),
                                weight: .semibold,
                                design: .monospaced,
                                maxScale: 1.4
                            )
                            .foregroundStyle(.primary.opacity(0.94))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                .environment(\.layoutDirection, .leftToRight)

            case let .coordinates(latitude, longitude):
                VStack(alignment: .leading, spacing: 2) {
                    if !metrics.isShortCard { eyebrow(symbol: "location", label: "Coordinates") }
                    Text(latitude)
                        .scaledFont(size: metrics.points(14), weight: .semibold, design: .monospaced, maxScale: 1.4)
                        .monospacedDigit()
                        .foregroundStyle(.primary.opacity(0.94))
                        .lineLimit(1)
                    Text(longitude)
                        .scaledFont(size: metrics.points(14), weight: .semibold, design: .monospaced, maxScale: 1.4)
                        .monospacedDigit()
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        .lineLimit(1)
                }
                .environment(\.layoutDirection, .leftToRight)

            case let .eventDate(monthShort, dayNumber, weekdayShort, timeText, title):
                eventDateBody(
                    monthShort: monthShort, dayNumber: dayNumber, weekdayShort: weekdayShort,
                    timeText: timeText, title: title
                )

            case let .address(street, locality):
                VStack(alignment: .leading, spacing: 2) {
                    if !metrics.isShortCard { eyebrow(symbol: "mappin.and.ellipse", label: "Address") }
                    Text(street)
                        .scaledFont(size: metrics.points(14), weight: .semibold, maxScale: 1.4)
                        .foregroundStyle(.primary.opacity(0.94))
                        .lineLimit(metrics.isShortCard ? 1 : 2)
                    if let locality {
                        Text(locality)
                            .scaledFont(size: metrics.points(12), maxScale: 1.4)
                            .foregroundStyle(AdaptiveContrast.quiet(contrast))
                            .lineLimit(1)
                    }
                }
                .environment(\.layoutDirection, CardBodyText.direction(for: .text, text: street) ?? layoutDirection)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func eventDateBody(
        monthShort: String, dayNumber: String, weekdayShort: String?, timeText: String?, title: String
    )
    -> some View {
        let subtitle = [weekdayShort, timeText].compactMap(\.self).joined(separator: " \u{00B7} ")
        let direction = CardBodyText.direction(for: .text, text: title) ?? layoutDirection
        if metrics.isShortCard || metrics.isNarrowCard {
            VStack(alignment: .leading, spacing: 2) {
                let dateEyebrow = ["\(monthShort) \(dayNumber)", subtitle.isEmpty ? nil : subtitle]
                    .compactMap(\.self)
                    .joined(separator: " \u{00B7} ")
                eyebrow(symbol: "calendar", label: dateEyebrow)
                Text(title)
                    .scaledFont(size: metrics.points(13.5), weight: .semibold, maxScale: 1.4)
                    .foregroundStyle(.primary.opacity(0.94))
                    .lineLimit(metrics.isShortCard ? 1 : 2)
            }
            .environment(\.layoutDirection, direction)
        } else {
            let isAccessibility = typeSize.isAccessibilitySize
            let tileWidth: CGFloat = isAccessibility ? 56 : 40
            HStack(alignment: .top, spacing: isAccessibility ? 12 : 8) {
                VStack(spacing: 0) {
                    Text(monthShort)
                        .scaledFont(size: 10, weight: .bold, maxScale: isAccessibility ? 1.4 : 1.05)
                        .foregroundStyle(accentLabel)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2)
                        .background(accent)
                    Text(dayNumber)
                        .scaledFont(
                            size: 17, weight: .bold, design: .rounded, maxScale: isAccessibility ? 1.4 : 1.05
                        )
                        .monospacedDigit()
                        .foregroundStyle(.primary.opacity(0.94))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2.5)
                }
                .frame(width: tileWidth)
                .background(Color.primary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            Color.primary.opacity(contrast == .increased ? 0.35 : 0.12),
                            lineWidth: contrast == .increased ? 1 : 0.5
                        )
                )
                VStack(alignment: .leading, spacing: isAccessibility ? 4 : 2) {
                    Text(title)
                        .scaledFont(size: metrics.points(13), weight: .semibold, maxScale: CardMetrics.maxTextScale)
                        .foregroundStyle(.primary.opacity(0.94))
                        .lineLimit(isAccessibility ? 3 : 2)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .scaledFont(size: 11, weight: .medium, maxScale: isAccessibility ? 1.45 : 1.15)
                            .foregroundStyle(AdaptiveContrast.quiet(contrast))
                            .lineLimit(isAccessibility ? 2 : 1)
                    }
                }
                Spacer(minLength: 0)
            }
            .environment(\.layoutDirection, direction)
        }
    }

    private func trackingAttributed(grouped: String, lastFour: String) -> AttributedString {
        let groupedSize = MobileCardSpecimenPalette.dynamicPoints(
            max(10, metrics.points(12.5)), for: typeSize, maxScale: 1.4
        )
        let tailSize = MobileCardSpecimenPalette.dynamicPoints(
            max(10, metrics.points(14)), for: typeSize, maxScale: 1.45
        )
        var result = AttributedString(grouped + " ")
        result.font = .system(size: groupedSize, weight: .regular, design: .monospaced)
        result.foregroundColor = Color.primary.opacity(contrast == .increased ? 0.90 : 0.68)
        var tail = AttributedString(lastFour)
        tail.font = .system(size: tailSize, weight: .bold, design: .monospaced)
        tail.foregroundColor = Color.primary.opacity(0.96)
        result.append(tail)
        return result
    }

    private func eyebrow(symbol: String, label: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .scaledFont(size: 10, weight: .semibold, maxScale: 1.15)
                .foregroundStyle(accent)
            Text(label)
                .scaledFont(size: 10, weight: .semibold, maxScale: 1.15)
                .foregroundStyle(AdaptiveContrast.quiet(contrast))
                .lineLimit(1)
        }
    }
}

/// C9: Tactile inline token chips for Snippet templates on iOS/iPadOS/Keyboard/AutoFill.
public struct MobileSnippetSpecimenView: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.dynamicTypeSize) private var typeSize
    public let rawText: String
    public let metrics: CardMetrics
    public var hasTitle = false

    public init(rawText: String, metrics: CardMetrics, hasTitle: Bool = false) {
        self.rawText = rawText
        self.metrics = metrics
        self.hasTitle = hasTitle
    }

    public var body: some View {
        let segments = SnippetCardText.segments(SnippetCardText.withoutCutToken(rawText))
        let plainDirection = segments.map(\.text).joined()
        let resolved = CardBodyText.direction(for: .text, text: plainDirection)
        let lineSpacing: CGFloat = metrics.isShortCard ? 1.5 : 3
        let baseSize = MobileCardSpecimenPalette.dynamicPoints(
            max(10, metrics.points(13.5)), for: typeSize, maxScale: 1.45
        )
        let lineCap = metrics.rowBudget(rowHeight: baseSize * 1.3 + lineSpacing, hasTitle: hasTitle)
        Text(attributedSnippet(from: segments))
            .lineSpacing(lineSpacing)
            .multilineTextAlignment(.leading)
            .lineLimit(lineCap)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .clipped()
            .environment(\.layoutDirection, resolved ?? layoutDirection)
    }

    private func attributedSnippet(from segments: [SnippetCardText.Segment]) -> AttributedString {
        let baseSize = MobileCardSpecimenPalette.dynamicPoints(
            max(10, metrics.points(13.5)), for: typeSize, maxScale: 1.45
        )
        let chipSize = max(10, baseSize - 1)
        var out = AttributedString()
        for segment in segments {
            let safeText = DisplayTextSanitizer.stripBidiOverrides(segment.text)
            let nonBreakingLabel = safeText.count <= 24 ? safeText
                .replacingOccurrences(of: " ", with: "\u{00A0}") : safeText
            switch segment.kind {
            case .plain:
                var part = AttributedString(safeText)
                part.font = .system(size: baseSize, weight: .regular)
                part.foregroundColor = Color.primary.opacity(0.92)
                out.append(part)
            case .prompt:
                var part = AttributedString("\u{202F}\(nonBreakingLabel)\u{202F}")
                part.font = .system(size: chipSize, weight: .semibold)
                part.foregroundColor = accent
                part.backgroundColor = accent.opacity(contrast == .increased ? 0.22 : 0.14)
                out.append(part)
            case .choice:
                var part = AttributedString("\u{202F}\(nonBreakingLabel)\u{202F}\u{25BE}\u{202F}")
                part.font = .system(size: chipSize, weight: .semibold)
                part.foregroundColor = accent
                part.backgroundColor = accent.opacity(contrast == .increased ? 0.22 : 0.14)
                out.append(part)
            case .autoFill:
                var part = AttributedString("\u{202F}\(nonBreakingLabel)\u{202F}")
                part.font = .system(size: chipSize, weight: .medium, design: .monospaced)
                part.foregroundColor = Color.primary.opacity(0.84)
                part.backgroundColor = Color.primary.opacity(contrast == .increased ? 0.16 : 0.08)
                out.append(part)
            case .optionalText:
                var part = AttributedString(safeText)
                part.font = .system(size: baseSize, weight: .regular)
                part.foregroundColor = Color.primary.opacity(contrast == .increased ? 0.78 : 0.56)
                out.append(part)
            }
        }
        return out
    }
}
