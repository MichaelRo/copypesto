// SPDX-License-Identifier: MIT
import PestoCore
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
        case let .jsonObject(pairs, _):
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(pairs.prefix(isRoomy ? 4 : 3).enumerated()), id: \.offset) { idx, pair in
                    HStack(spacing: 4) {
                        Text(pair.key).font(.caption2.monospaced().weight(.medium))
                            .foregroundStyle(isFlattened ? Color.primary : accent)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Text(pair.value).font(.caption2.monospaced()).lineLimit(1)
                        if idx == 0 {
                            Text("{}")
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color.primary.opacity(0.65))
                                .padding(.horizontal, 3)
                                .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 3))
                                .fixedSize()
                                .accessibilityHidden(true)
                        }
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
                    Text(path).font(.caption2.monospaced()).foregroundStyle(Color.primary.opacity(0.7)).lineLimit(2)
                }
            }
        default:
            Text(CardPreviewText.withBreakOpportunities(words)).font(.caption2.monospaced()).lineLimit(8)
        }
    }

    private var fileBody: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: clip.fileSymbol ?? "doc")
                    .font(.title3)
                    .foregroundStyle(Color.primary.opacity(0.7))
                    .accessibilityHidden(true)
                if let ext = clip.fileExtension, !ext.isEmpty {
                    Text(ext)
                        .font(.caption2.monospaced().weight(.bold))
                        .foregroundStyle(Color.primary.opacity(0.8))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .overlay(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.3), lineWidth: 0.75)
                        )
                }
            }
            Text(clip.text).font(.footnote.weight(.medium)).lineLimit(3)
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

    private var words: String {
        clip.shownText
    }

    private var isShort: Bool {
        words.count <= CardTreatment.shortTextLimit && !words.contains(where: \.isNewline)
            && !ShortTextSpecimen.isLikelyOTPCode(words)
    }
}
