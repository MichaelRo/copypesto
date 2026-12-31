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
    /// Reserves trailing room for the top-trailing `[✓]` / `circle` multi-select badge (M8).
    var avoidsTopTrailingBadge = false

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
                    let topRatio: CGFloat = proxy.size.height < 155 ? 0.35 : 0.44
                    let topHeight = proxy.size.height * topRatio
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
                    .background(surface.opacity(PictureScrim.pillOpacity), in: Capsule(style: .circular))
                    .overlay(Capsule(style: .circular).strokeBorder(Color.primary.opacity(0.24), lineWidth: 0.5))
                    .padding(.top, 8)
                    .padding(.trailing, avoidsTopTrailingBadge ? 30 : 8)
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
/// Uses a statically cached 6x6 pt tileable `NSImage` (1 GPU textured quad, ~576 bytes process-wide) instead of a
/// per-card SwiftUI `Canvas` backing store.
struct MicroDotAlphaGrid: View {
    @Environment(\.colorScheme) private var colorScheme
    var customBase: Color?
    var darkDots: Bool?

    private static let darkDotTile: NSImage = makeTile(dark: true)
    private static let lightDotTile: NSImage = makeTile(dark: false)

    private static func makeTile(dark: Bool) -> NSImage {
        let pixels = 12
        let size = NSSize(width: 6, height: 6)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pixels,
            height: pixels,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return NSImage(size: size)
        }
        ctx.scaleBy(x: 2, y: 2)
        let color = dark ? CGColor(gray: 0, alpha: 0.14) : CGColor(gray: 1, alpha: 0.16)
        ctx.setFillColor(color)
        ctx.fillEllipse(in: CGRect(x: 2.2, y: 2.2, width: 1.6, height: 1.6))
        guard let cgImage = ctx.makeImage() else { return NSImage(size: size) }
        return NSImage(cgImage: cgImage, size: size)
    }

    var body: some View {
        let bg = customBase ?? (colorScheme == .dark ? Color(white: 0.16) : Color(white: 0.94))
        let usesDarkDots = darkDots ?? (colorScheme != .dark)
        ZStack {
            bg
            Image(nsImage: usesDarkDots ? Self.darkDotTile : Self.lightDotTile)
                .resizable(resizingMode: .tile)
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
        let segments = SnippetCardText.segments(SnippetCardText.withoutCutToken(rawText))
        let plainDirection = segments.map(\.text).joined()
        let direction: LayoutDirection? = switch TextDirection.forClip(type: .text, text: plainDirection) {
        case .leftToRight: .leftToRight
        case .rightToLeft: .rightToLeft
        case nil: nil
        }
        Text(attributedSnippet(from: segments))
            .lineSpacing(3)
            .multilineTextAlignment(.leading)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, maxHeight: budget, alignment: .topLeading)
            .clipped()
            .environment(\.layoutDirection, direction ?? layoutDirection)
    }

    private func attributedSnippet(from segments: [SnippetCardText.Segment]) -> AttributedString {
        let baseSize = max(10, scaled(13.5))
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

/// C11: Calm Swiss Vault mask layout for all 9 secret categories (never reads plaintext).
struct SecretMaskSpecimenBody: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let display: SecretMaskDisplay
    let maskSize: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if display.isPEMBlock {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\u{2500}\u{2500} BEGIN KEY \u{2500}\u{2500}")
                        .scaledFont(size: 10, weight: .medium, design: .monospaced, maxScale: 1.1)
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        .lineLimit(1)
                    Text(display.maskBody)
                        .scaledFont(size: maskSize, weight: .medium, design: .monospaced, maxScale: 1.2)
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        .lineLimit(1)
                }
            } else if let compact = display.compactMask, let tail = display.tailAccent {
                ViewThatFits(in: .horizontal) {
                    Text(attributed(lead: nil, body: display.maskBody, tail: tail))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Text(attributed(lead: nil, body: String(compact.dropLast(tail.count)), tail: tail))
                        .lineLimit(1)
                }
            } else {
                Text(attributed(lead: display.leadAccent, body: display.maskBody, tail: display.tailAccent))
                    .lineLimit(display.maskBody.contains("\n") ? 2 : 1)
                    .minimumScaleFactor(0.82)
            }
            if let subline = display.subline {
                Text(subline)
                    .scaledFont(size: 10.5, weight: .medium, maxScale: 1.15)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(1)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func attributed(lead: String?, body: String, tail: String?) -> AttributedString {
        var out = AttributedString()
        if let lead {
            var part = AttributedString(lead)
            part.font = .system(size: maskSize, weight: .semibold, design: .monospaced)
            part.foregroundColor = Color.primary.opacity(0.94)
            out.append(part)
        }
        var mid = AttributedString(body)
        mid.font = .system(size: maskSize, weight: .medium, design: .monospaced)
        mid.foregroundColor = Color.primary.opacity(contrast == .increased ? 0.84 : 0.56)
        out.append(mid)
        if let tail {
            var end = AttributedString(tail)
            end.font = .system(size: maskSize, weight: .bold, design: .monospaced)
            end.foregroundColor = Color.primary.opacity(0.96)
            out.append(end)
        }
        return out
    }
}
