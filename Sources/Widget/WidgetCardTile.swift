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
                WidgetCardBody(clip: clip, ink: ink, isRoomy: isRoomy || isWholeWidget)
                    .frame(
                        maxWidth: .infinity, maxHeight: .infinity,
                        alignment: clip.kind == .color ? .bottomLeading : .topLeading
                    )
                    .environment(\.layoutDirection, bodyDirection)
                    .privacySensitive()
            }
            WidgetFootLine(
                clip: clip, now: now, accent: palette.accent,
                ink: clip.kind == .image && !isFlattened ? .white : ink, copied: copied,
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

/// A card's content for its kind: short text large, longer text in whole lines, a link's host large with its path
/// small, code in monospace, a color's hex in its ink, a file by its name.
struct WidgetCardBody: View {
    let clip: WidgetClip
    let ink: Color?
    let isRoomy: Bool

    var body: some View {
        switch clip.kind {
        case .url where clip.linkHost != nil:
            VStack(alignment: .leading, spacing: 2) {
                Text(clip.linkHost ?? "")
                    .font((isRoomy ? Font.title3 : .headline).weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let path = clip.linkPath {
                    Text(path).font(.caption2).foregroundStyle(Color.primary.opacity(0.7)).lineLimit(isRoomy ? 3 : 2)
                }
            }
        case .color:
            Text(clip.colorHex.map { "#\($0)" } ?? clip.text)
                .font((isRoomy ? Font.title2 : .headline).monospaced().weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(ink ?? Color.primary)
        case .code:
            Text(CardPreviewText.withBreakOpportunities(words)).font(.caption2.monospaced()).lineLimit(8)
        case .file:
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "doc").font(.title3).foregroundStyle(Color.primary.opacity(0.7))
                    .accessibilityHidden(true)
                Text(clip.text).font(.footnote.weight(.medium)).lineLimit(3)
            }
        case .text where CardPreviewText.isSingleGlyph(clip.text):
            Text(clip.text.trimmingCharacters(in: .whitespacesAndNewlines))
                .font(.system(size: 64))
                .lineLimit(1)
                .minimumScaleFactor(0.3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        default:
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

    private var words: String {
        clip.shownText
    }

    private var isShort: Bool {
        words.count <= CardTreatment.shortTextLimit && !words.contains(where: \.isNewline)
    }
}
