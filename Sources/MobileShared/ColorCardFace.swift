// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// C7: Pantone Specimen & Horizontal Split-Alpha Swatch for iOS/iPadOS/Keyboard/AutoFill.
/// Translucent clips place the alpha preview over a calm micro-dot grid in the top 44% and the 100% opaque hue in the
/// bottom 56%, guaranteeing ≥ 4.5:1 WCAG contrast for bottom labels and foot lines.
struct ColorCardFace<Foot: View>: View {
    let text: String
    let fill: HexColorComponents
    let ink: CardInk
    let metrics: CardMetrics
    var title: String?
    @ViewBuilder let foot: () -> Foot
    @Environment(\.colorScheme) private var colorScheme

    static func resolvedInk(for fill: HexColorComponents, fallback: CardInk, isDark: Bool) -> CardInk {
        guard fill.hasTranslucentAlpha else { return fallback }
        let opaque = HexColorComponents(red: fill.red, green: fill.green, blue: fill.blue, alpha: 1)
        return CardInk.forFill(opaque, backdropIsDark: isDark)
    }

    var body: some View {
        let effectiveInk = Self.resolvedInk(for: fill, fallback: ink, isDark: colorScheme == .dark)
        let inkColor: Color = effectiveInk == .white ? .white : .black
        let label = CardPreviewText.display(text)
        let swatch = Color(.sRGB, red: fill.red, green: fill.green, blue: fill.blue, opacity: fill.alpha)
        let opaque = Color(.sRGB, red: fill.red, green: fill.green, blue: fill.blue, opacity: 1)

        ZStack(alignment: .bottomLeading) {
            ZStack(alignment: .topTrailing) {
                if fill.hasTranslucentAlpha {
                    GeometryReader { proxy in
                        VStack(spacing: 0) {
                            ZStack {
                                MobileMicroDotGrid()
                                swatch
                            }
                            .frame(height: proxy.size.height * (metrics.isShortCard ? 0.32 : 0.44))
                            opaque
                        }
                    }
                    Text("\(fill.alphaPercent)%")
                        .scaledFont(size: 10, weight: .semibold, design: .monospaced, maxScale: 1.1)
                        .monospacedDigit()
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.62), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
                        .padding(metrics.isShortCard ? 5 : 8)
                } else {
                    swatch
                }
            }
            VStack(alignment: .leading, spacing: metrics.effectiveFootGap) {
                VStack(alignment: .leading, spacing: 2) {
                    if let title {
                        Text(title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(inkColor)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    if label.contains("("), !metrics.isShortCard {
                        Text(fill.opaqueHexString)
                            .scaledFont(size: 10, weight: .semibold, design: .monospaced, maxScale: 1.1)
                            .foregroundStyle(inkColor.opacity(0.78))
                            .lineLimit(1)
                    }
                    Text(label)
                        .scaledFont(
                            size: metrics.points(CardInk.labelPoints(forLength: label.count)),
                            weight: .semibold,
                            design: .monospaced,
                            maxScale: CardMetrics.maxTextScale
                        )
                        .lineLimit(metrics.isShortCard ? 1 : 2)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(inkColor)
                }
                foot()
            }
            .padding(metrics.cardInset)
            .environment(\.colorScheme, effectiveInk == .white ? .dark : .light)
        }
    }
}

/// Subtle 6pt neutral micro-dot grid drawn behind translucent color swatches (C7) and transparent studio mattes (C6).
/// Uses a statically cached 6x6 pt tileable `UIImage` (1 GPU textured quad, ~576 bytes process-wide) instead of a
/// per-card SwiftUI `Canvas` backing store.
struct MobileMicroDotGrid: View {
    @Environment(\.colorScheme) private var colorScheme
    var customBase: Color?
    var darkDots: Bool?

    private static let darkDotTile: UIImage = makeTile(dark: true)
    private static let lightDotTile: UIImage = makeTile(dark: false)

    private static func makeTile(dark: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 6, height: 6), format: format).image { _ in
            (dark ? UIColor.black.withAlphaComponent(0.14) : UIColor.white.withAlphaComponent(0.16)).setFill()
            UIBezierPath(ovalIn: CGRect(x: 2.2, y: 2.2, width: 1.6, height: 1.6)).fill()
        }
    }

    var body: some View {
        let bg = customBase ?? (colorScheme == .dark ? Color(white: 0.16) : Color(white: 0.94))
        let usesDarkDots = darkDots ?? (colorScheme != .dark)
        ZStack {
            bg
            Image(uiImage: usesDarkDots ? Self.darkDotTile : Self.lightDotTile)
                .resizable(resizingMode: .tile)
        }
    }
}
