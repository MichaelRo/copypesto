// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// C7: Pantone Specimen & Horizontal Split-Alpha Swatch background for translucent and opaque color clips.
/// Translucent clips place the alpha preview over a calm micro-dot grid in the top 44% and the 100% opaque hue in
/// the bottom 56%, ensuring all bottom text and chrome sit on solid opaque ink with ≥ 4.5:1 WCAG contrast.
struct ColorSwatchBackdrop: View {
    @Environment(\.pestoSurface) private var surface
    @Environment(\.colorScheme) private var colorScheme
    let fill: HexColorComponents
    let swatchColor: Color
    var cornerRadius: CGFloat = 12

    private var opaqueColor: Color {
        Color(red: fill.red, green: fill.green, blue: fill.blue)
    }

    private var needsHairlineGuard: Bool {
        fill.luminance > 0.85 || fill.luminance < 0.06
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if fill.hasTranslucentAlpha {
                GeometryReader { proxy in
                    let topHeight = proxy.size.height * 0.44
                    VStack(spacing: 0) {
                        ZStack {
                            MicroDotAlphaGrid()
                            swatchColor
                        }
                        .frame(height: topHeight)
                        opaqueColor
                    }
                }
                Text("\(fill.alphaPercent)%")
                    .scaledFont(size: 10, weight: .semibold, design: .monospaced, maxScale: 1.1)
                    .monospacedDigit()
                    .foregroundStyle(colorScheme == .dark ? Color.white : Color.black)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(surface.opacity(PictureScrim.pillOpacity), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.24), lineWidth: 0.5))
                    .padding(8)
            } else {
                swatchColor
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            if needsHairlineGuard {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.24), lineWidth: 0.5)
            }
        }
    }
}

/// Subtle 6pt neutral micro-dot grid drawn behind translucent colors (C7) and low-contrast transparent assets (C6).
struct MicroDotAlphaGrid: View {
    @Environment(\.colorScheme) private var colorScheme
    var customBase: Color?

    var body: some View {
        Canvas { ctx, size in
            let bg = customBase ?? (colorScheme == .dark ? Color(white: 0.16) : Color(white: 0.94))
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(bg))
            let dotColor = colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.12)
            let step: CGFloat = 6
            var y: CGFloat = 3
            while y < size.height {
                var x: CGFloat = 3
                while x < size.width {
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6)),
                        with: .color(dotColor)
                    )
                    x += step
                }
                y += step
            }
        }
    }
}

/// C9: Tactile Inline Token Chips for Snippet templates (Prompt vs Choice `▾` vs Auto-Fill vs Optional clauses).
struct SnippetSpecimenBody: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.layoutDirection) private var layoutDirection
    let rawText: String
    let cardDimensions: CGSize
    let hasTitle: Bool

    private func scaled(_ base: CGFloat) -> CGFloat {
        CardTextScale.size(base, cardWidth: cardDimensions.width)
    }

    var body: some View {
        let budget = CardLayout.textBlockHeight(for: cardDimensions, hasTitle: hasTitle)
        let plainDirection = SnippetCardText.plain(rawText)
        let direction: LayoutDirection? = switch TextDirection.forClip(type: .text, text: plainDirection) {
        case .leftToRight: .leftToRight
        case .rightToLeft: .rightToLeft
        case nil: nil
        }
        Text(attributedSnippet)
            .lineSpacing(3)
            .multilineTextAlignment(.leading)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, maxHeight: budget, alignment: .topLeading)
            .environment(\.layoutDirection, direction ?? layoutDirection)
    }

    private var attributedSnippet: AttributedString {
        let segments = SnippetCardText.segments(SnippetCardText.withoutCutToken(rawText))
        let baseSize = max(10, scaled(13.5))
        let chipSize = max(10, baseSize - 1)
        var out = AttributedString()
        for segment in segments {
            switch segment.kind {
            case .plain:
                var part = AttributedString(segment.text)
                part.font = .system(size: baseSize, weight: .regular)
                part.foregroundColor = Color.primary.opacity(0.92)
                out.append(part)
            case .prompt:
                var part = AttributedString("\u{2005}\(segment.text)\u{2005}")
                part.font = .system(size: chipSize, weight: .semibold)
                part.foregroundColor = accent
                part.backgroundColor = accent.opacity(contrast == .increased ? 0.22 : 0.14)
                out.append(part)
            case .choice:
                var part = AttributedString("\u{2005}\(segment.text)\u{202F}\u{25BE}\u{2005}")
                part.font = .system(size: chipSize, weight: .semibold)
                part.foregroundColor = accent
                part.backgroundColor = accent.opacity(contrast == .increased ? 0.22 : 0.14)
                out.append(part)
            case .autoFill:
                var part = AttributedString("\u{2005}\(segment.text)\u{2005}")
                part.font = .system(size: chipSize, weight: .medium, design: .monospaced)
                part.foregroundColor = Color.primary.opacity(0.84)
                part.backgroundColor = Color.primary.opacity(contrast == .increased ? 0.16 : 0.08)
                out.append(part)
            case .optionalText:
                var part = AttributedString(segment.text)
                part.font = .system(size: baseSize, weight: .regular)
                part.foregroundColor = Color.primary.opacity(contrast == .increased ? 0.78 : 0.56)
                out.append(part)
            }
        }
        return out
    }
}
