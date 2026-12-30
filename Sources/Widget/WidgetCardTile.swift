// SPDX-License-Identifier: MIT
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif
#if PESTO_MOBILE_TESTS
import PestoMobileUI
#endif
import SwiftUI
import WidgetKit

/// One clip as a Pesto card at widget scale: the card's white (white at 10 percent on a dark ground) with its
/// hairline, or the color itself, or the picture; the content set as the card sets it; one quiet foot line. In the
/// small widget the card is the whole widget (`isWholeWidget`), so it draws no edge of its own.
struct WidgetCardTile: View {
    let clip: WidgetClip
    let now: Date
    let palette: WidgetPalette
    var copied = false
    var isWholeWidget = false
    var isRoomy = false
    /// The app's icon from the snapshot (ADR 0023).
    var appIcon: Data?
    /// The picture's thumbnail from `WidgetSnapshot.thumbnails` (falls back to legacy `clip.thumbnail`).
    var thumbnail: Data?

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.layoutDirection) private var environmentDirection

    private static let corner: CGFloat = 12
    /// Under the foot line of a picture, so its white text reads on any picture.
    static let scrim = LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)

    var body: some View {
        let ink = isFlattened ? nil : clip.colorHex.map(palette.ink(onSwatch:))
        VStack(alignment: .leading, spacing: 4) {
            if clip.kind == .image, isFlattened {
                picture.clipShape(.rect(cornerRadius: 6, style: .continuous))
            } else if clip.kind == .image {
                Spacer(minLength: 0)
            } else {
                let bodyDirection: LayoutDirection = switch TextDirection.forClip(
                    type: clip.kind,
                    text: clip.shownText
                ) {
                case .leftToRight: .leftToRight
                case .rightToLeft: .rightToLeft
                case nil: environmentDirection
                }
                WidgetCardBody(
                    clip: clip,
                    ink: ink,
                    accent: palette.accent,
                    isRoomy: isRoomy || isWholeWidget,
                    isFlattened: isFlattened
                )
                .frame(
                    maxWidth: .infinity, maxHeight: .infinity,
                    alignment: clip.kind == .color && !isFlattened ? .bottomLeading : .topLeading
                )
                .environment(\.layoutDirection, bodyDirection)
                .privacySensitive()
            }
            WidgetFootLine(
                clip: clip, now: now, accent: palette.accent,
                ink: clip.kind == .image && !isFlattened ? .white : ink, copied: copied,
                showsGIF: clip.kind == .image && clip.isAnimated,
                appIcon: renderingMode == .fullColor ? appIcon : nil
            )
        }
        .multilineTextAlignment(.leading)
        .padding(inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            ZStack {
                if !isWholeWidget {
                    ground
                    if clip.kind == .image, !isFlattened { Self.scrim }
                }
                if let glow { WidgetGlow(glow: glow) }
            }
        }
        .clipShape(.rect(cornerRadius: isWholeWidget ? 0 : Self.corner, style: .continuous))
        .overlay {
            if !isWholeWidget, isFlattened || (clip.colorHex == nil && clip.kind != .image) {
                RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
                    .strokeBorder(palette.hairline, lineWidth: 0.75)
            }
        }
        .foregroundStyle(Color.primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(copied ? String(localized: "Copied") : WidgetClipSpeech.label(clip, now: now))
    }

    /// The foot glow in the app's color, as Pesto's card draws it (ADR 0013): only in full color, where a tinted or
    /// clear Home Screen and the Mac's desktop would turn it into a grey smear, and never on a picture or a color.
    private var glow: CardGlow? {
        guard renderingMode == .fullColor, clip.kind != .image, clip.kind != .color else { return nil }
        return CardGlow.decide(
            colorHex: clip.sourceColorHex, themeAccentHex: palette.accentHex, isDark: palette.isDark, isGlass: false,
            increaseContrast: contrast == .increased, isSelected: false
        )
    }

    /// A Clear or Tinted Home Screen, and the Mac's desktop behind other windows, keep only how opaque a thing is: a
    /// filled card, swatch or shade would become one solid block with its text lost in it.
    private var isFlattened: Bool {
        renderingMode != .fullColor
    }

    private var inset: CGFloat {
        isWholeWidget ? 0 : 10
    }

    @ViewBuilder
    private var ground: some View {
        if isFlattened {
            Color.primary.opacity(0.12)
        } else if let hex = clip.colorHex, let color = WidgetPalette.color(hex) {
            color
        } else if clip.kind == .image {
            picture
        } else {
            palette.card
        }
    }

    private var picture: some View {
        WidgetPicture(
            data: thumbnail ?? clip.thumbnail, sourceBundleID: clip.sourceBundleID, signals: clip.pictureSignals
        )
        .privacySensitive()
    }
}

/// A card's content for its kind at widget scale: glyph/emoji clusters, smart links, Clear/Tinted color swatches,
/// semantic file badges, code lenses, entities, and calm text.
struct WidgetCardBody: View {
    let clip: WidgetClip
    let ink: Color?
    let accent: Color
    let isRoomy: Bool
    let isFlattened: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    private var quietOpacity: Double {
        contrast == .increased ? 0.92 : 0.70
    }

    var body: some View {
        switch clip.kind {
        case .url where clip.linkHost != nil:
            urlBody
        case .color:
            colorBody
        case .code:
            codeBody
        case .file:
            fileBody
        default:
            textBody
        }
    }

    @ViewBuilder
    private var urlBody: some View {
        let host = clip.linkHost ?? ""
        let path = clip.linkPath ?? ""
        let shape = CardSpecimen.linkShape(host: host, path: path)
        switch shape {
        case let .repository(_, owner, repo, detail):
            VStack(alignment: .leading, spacing: 2) {
                Text("\(owner) /")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color.primary.opacity(0.7))
                    .lineLimit(1)
                Text(repo)
                    .font((isRoomy ? Font.title3 : .headline).weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                if let detail {
                    Text("\(detail) \u{00B7} \(host)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(Color.primary.opacity(0.7))
                        .lineLimit(1)
                }
            }
        case let .meeting(provider, _, roomCode):
            VStack(alignment: .leading, spacing: 2) {
                Label(provider, systemImage: "video")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.primary.opacity(0.7))
                Text(roomCode)
                    .font(.headline.monospaced().weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
        case let .slackLink(workspace, channelID, detail, timestamp):
            VStack(alignment: .leading, spacing: 2) {
                Label("Slack \u{00B7} \(workspace)", systemImage: "number")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.primary.opacity(quietOpacity))
                    .lineLimit(1)
                Text(detail ?? channelID ?? workspace)
                    .font((isRoomy ? Font.title3 : .headline).weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                let sub = [
                    channelID,
                    timestamp.map { Date(timeIntervalSince1970: $0).formatted(date: .abbreviated, time: .shortened) }
                ].compactMap(\.self).joined(separator: " \u{00B7} ")
                if !sub.isEmpty {
                    Text(sub)
                        .font(.caption2.monospaced())
                        .foregroundStyle(Color.primary.opacity(quietOpacity))
                        .lineLimit(1)
                }
            }
        default:
            VStack(alignment: .leading, spacing: 2) {
                Text(host)
                    .font((isRoomy ? Font.title3 : .headline).weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !path.isEmpty {
                    Text(path).font(.caption2).foregroundStyle(Color.primary.opacity(0.7)).lineLimit(isRoomy ? 3 : 2)
                }
            }
        }
    }

    @ViewBuilder
    private var colorBody: some View {
        let primaryLabel = clip.colorLiteral ?? clip.colorHex.map { "#\($0)" } ?? clip.text
        if isFlattened {
            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.6), lineWidth: 1.5)
                    .overlay {
                        Image(systemName: "paintpalette")
                            .font(.caption)
                            .foregroundStyle(Color.primary.opacity(0.8))
                    }
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)
                Text(primaryLabel)
                    .font((isRoomy ? Font.headline : .subheadline).monospaced().weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.65)
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                if let literal = clip.colorLiteral, literal.contains("("), let hex = clip.colorHex {
                    Text("#\(hex)")
                        .font(.caption2.monospaced().weight(.semibold))
                        .foregroundStyle((ink ?? Color.primary).opacity(0.78))
                        .lineLimit(1)
                }
                Text(primaryLabel)
                    .font((isRoomy ? Font.title2 : .headline).monospaced().weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(ink ?? Color.primary)
            }
        }
    }

    @ViewBuilder
    private var codeBody: some View {
        switch CardSpecimen.codeSpecimen(for: words, language: clip.detectedLanguage) {
        case let .jsonObject(pairs, totalKeys):
            let maxRows = isRoomy ? 4 : 3
            let visible = Array(pairs.prefix(maxRows))
            let overflowLabel = totalKeys > visible.count ? "JSON \u{00B7} \(totalKeys)" : "JSON"
            VStack(alignment: .leading, spacing: 2) {
                if isRoomy {
                    widgetJSONEyebrow(sigil: "{}", label: overflowLabel)
                }
                ForEach(Array(visible.enumerated()), id: \.offset) { _, pair in
                    HStack(spacing: 4) {
                        Text(pair.key).font(.caption2.monospaced().weight(.medium))
                            .foregroundStyle(isFlattened ? Color.primary : accent)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(pair.value).font(.caption2.monospaced()).monospacedDigit().lineLimit(1)
                    }
                }
            }
        case let .jsonArray(items, totalCount):
            let maxRows = isRoomy ? 4 : 3
            let visible = Array(items.prefix(maxRows))
            let overflowLabel = totalCount > visible.count ? "JSON \u{00B7} \(totalCount)" : "JSON"
            VStack(alignment: .leading, spacing: 2) {
                if isRoomy {
                    widgetJSONEyebrow(sigil: "[]", label: overflowLabel)
                }
                ForEach(Array(visible.enumerated()), id: \.offset) { idx, item in
                    HStack(spacing: 4) {
                        Text("\(idx)").font(.caption2.monospaced().weight(.medium))
                            .foregroundStyle(Color.primary.opacity(contrast == .increased ? 0.88 : 0.65))
                            .monospacedDigit()
                            .frame(minWidth: 10, alignment: .trailing)
                        Text(item).font(.caption2.monospaced()).monospacedDigit().lineLimit(1)
                    }
                }
            }
        case let .httpRequest(method, host, path, _):
            VStack(alignment: .leading, spacing: 2) {
                Text("\(method) \(host)")
                    .font(.caption.monospaced().weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if let path {
                    Text(path).font(.caption2.monospaced()).foregroundStyle(Color.primary.opacity(quietOpacity))
                        .lineLimit(2)
                }
            }
        default:
            Text(CardPreviewText.withBreakOpportunities(words)).font(.caption2.monospaced()).lineLimit(8)
        }
    }

    private func widgetJSONEyebrow(sigil: String, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(sigil)
                .font(.caption2.monospaced().weight(.bold))
                .foregroundStyle(isFlattened ? Color.primary : accent)
                .fixedSize()
                .accessibilityHidden(true)
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.primary.opacity(quietOpacity))
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(0.8)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var fileBody: some View {
        HStack(alignment: .top, spacing: isRoomy ? 8 : 6) {
            FileSpecimenIcon(
                kind: widgetFileIconKind,
                size: isRoomy ? .compact : .widget,
                isFlattened: isFlattened
            )
            Text(clip.text).font(.footnote.weight(.medium)).lineLimit(3)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var widgetFileIconKind: FileSpecimenIcon.Kind {
        if clip.fileSymbol == "folder.fill" { return .folder }
        if clip.fileSymbol == "doc.on.doc.fill" {
            let parsedCount = clip.text.split(separator: " ").first.flatMap { Int($0) } ?? 0
            return .stack(count: parsedCount)
        }
        switch FileClip.visualKind(forExtension: clip.fileExtension ?? "") {
        case .folder:
            return .folder
        case let .stack(count):
            return .stack(count: count)
        case let .single(family, label, variant):
            let mappedFamily = FileSpecimenIcon.Family(rawValue: family.rawValue) ?? .generic
            let mappedVariant = FileSpecimenIcon.MotifVariant(rawValue: variant.rawValue) ?? .standard
            return .single(family: mappedFamily, extensionLabel: label, variant: mappedVariant)
        }
    }

    @ViewBuilder
    private var textBody: some View {
        if let glyph = GlyphSpecimen.parse(clip.text) {
            switch glyph {
            case let .emoji(str, _):
                Text(str)
                    .font(.system(size: 64))
                    .lineLimit(1)
                    .minimumScaleFactor(0.3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .symbol(str, name):
                VStack(spacing: 2) {
                    Text(str).font(.largeTitle).lineLimit(1).minimumScaleFactor(0.5)
                    if let name {
                        Text(name).font(.caption2).foregroundStyle(Color.primary.opacity(0.7)).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if let entity = clip.entityHint ?? EntityCardSpecimen.parseInstant(words) {
            entityBody(entity)
        } else if let technical = ShortTextSpecimen.parse(words), isTechnicalShortText(technical) {
            technicalShortTextBody(technical)
        } else {
            let shown = CardPreviewText.withBreakOpportunities(words)
            if isShort {
                Text(shown)
                    .font((isRoomy ? Font.title3 : .headline).weight(.semibold))
                    .lineLimit(4)
                    .minimumScaleFactor(0.8)
            } else {
                Text(shown.trimmingCharacters(in: .whitespacesAndNewlines))
                    .font(isRoomy ? .subheadline : .footnote)
                    .lineLimit(8)
            }
        }
    }

    @ViewBuilder
    private func entityBody(_ entity: EntityCardSpecimen) -> some View {
        switch entity {
        case let .email(local, domain):
            VStack(alignment: .leading, spacing: 2) {
                Text(local).font((isRoomy ? Font.headline : .subheadline).weight(.semibold)).lineLimit(1)
                Text("@\(domain)").font(.caption2).foregroundStyle(Color.primary.opacity(0.7)).lineLimit(1)
            }
        case let .tracking(carrier, _, lastFour):
            VStack(alignment: .leading, spacing: 2) {
                Label(carrier, systemImage: "shippingbox").font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.primary.opacity(0.7))
                Text("\u{2022}\u{2022}\u{2022}\u{2022} \(lastFour)")
                    .font(.headline.monospaced().weight(.semibold)).monospacedDigit().lineLimit(1)
            }
        case let .eventDate(month, day, _, time, title):
            VStack(alignment: .leading, spacing: 2) {
                Text("\(month) \(day)").font(.caption2.weight(.bold))
                    .foregroundStyle(isFlattened ? Color.primary : accent)
                Text(title).font(.footnote.weight(.semibold)).lineLimit(2)
                if let time { Text(time).font(.caption2).foregroundStyle(Color.primary.opacity(0.7)).lineLimit(1) }
            }
        case let .phone(prefix, body):
            Text([prefix, body].compactMap(\.self).joined(separator: " "))
                .font(.subheadline.monospaced().weight(.semibold)).monospacedDigit().lineLimit(2)
                .minimumScaleFactor(0.75)
                .environment(\.layoutDirection, .leftToRight)
        case let .coordinates(lat, lon):
            VStack(alignment: .leading, spacing: 1) {
                Text(lat).font(.caption.monospaced().weight(.semibold)).lineLimit(1)
                Text(lon).font(.caption.monospaced()).foregroundStyle(Color.primary.opacity(0.7)).lineLimit(1)
            }
            .environment(\.layoutDirection, .leftToRight)
        case let .address(street, locality):
            VStack(alignment: .leading, spacing: 2) {
                Text(street).font(.footnote.weight(.semibold)).lineLimit(2)
                if let locality {
                    Text(locality).font(.caption2).foregroundStyle(Color.primary.opacity(0.7)).lineLimit(1)
                }
            }
        }
    }

    private func isTechnicalShortText(_ specimen: ShortTextSpecimen) -> Bool {
        switch specimen {
        case .appLink, .hostname, .filePath, .isoTimestamp, .cron, .checksum, .ipAddress:
            true
        default:
            false
        }
    }

    @ViewBuilder
    private func technicalShortTextBody(_ specimen: ShortTextSpecimen) -> some View {
        switch specimen {
        case let .appLink(appName, scheme, target, symbolName):
            VStack(alignment: .leading, spacing: 2) {
                Label(appName, systemImage: symbolName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.primary.opacity(quietOpacity))
                    .lineLimit(1)
                Text(target ?? "\(scheme)://")
                    .font(.footnote.weight(.semibold))
                    .lineLimit(3)
            }
        case let .hostname(subdomain, domain):
            VStack(alignment: .leading, spacing: 2) {
                Text(subdomain ?? domain)
                    .font(.subheadline.monospaced().weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                if subdomain != nil {
                    Text(domain).font(.caption2.monospaced()).foregroundStyle(Color.primary.opacity(quietOpacity))
                        .lineLimit(1)
                }
            }
            .environment(\.layoutDirection, .leftToRight)
        case let .filePath(basename, parent, isDirectory):
            VStack(alignment: .leading, spacing: 2) {
                Label(isDirectory ? "Folder" : "Path", systemImage: isDirectory ? "folder" : "doc.text")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.primary.opacity(quietOpacity))
                Text(basename).font(.subheadline.monospaced().weight(.semibold)).lineLimit(2)
                if !parent.isEmpty {
                    Text(parent).font(.caption2.monospaced()).foregroundStyle(Color.primary.opacity(quietOpacity))
                        .truncationMode(.head).lineLimit(1)
                }
            }
            .environment(\.layoutDirection, .leftToRight)
        case let .isoTimestamp(timestamp, original):
            widgetTitledMono(
                title: Date(timeIntervalSince1970: timestamp).formatted(date: .abbreviated, time: .shortened),
                subtitle: original
            )
        case let .cron(expression, summary):
            widgetTitledMono(title: summary, subtitle: expression)
        case let .checksum(algorithm, prefix, suffix):
            VStack(alignment: .leading, spacing: 2) {
                Text(algorithm).font(.caption2.weight(.semibold)).foregroundStyle(Color.primary.opacity(quietOpacity))
                Text("\(prefix)\u{2026}\(suffix)")
                    .font(.subheadline.monospaced().weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .truncationMode(.middle)
            }
            .environment(\.layoutDirection, .leftToRight)
        case let .ipAddress(address, suffix):
            Text(address + (suffix ?? ""))
                .font(.subheadline.monospaced().weight(.semibold)).monospacedDigit()
                .lineLimit(2).minimumScaleFactor(0.75)
                .environment(\.layoutDirection, .leftToRight)
        default:
            EmptyView()
        }
    }

    private func widgetTitledMono(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote.weight(.semibold)).lineLimit(2)
            Text(subtitle)
                .font(.caption2.monospaced())
                .foregroundStyle(Color.primary.opacity(quietOpacity))
                .lineLimit(1)
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    private var words: String {
        clip.shownText
    }

    private var isShort: Bool {
        words.count <= CardTreatment.shortTextLimit && !words.contains(where: \.isNewline)
            && !ShortTextSpecimen.isLikelyOTPCode(words)
            && !words.hasPrefix("{{")
    }
}
