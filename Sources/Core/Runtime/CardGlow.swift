// SPDX-License-Identifier: MIT
import Foundation

/// The foot glow (ADR 0068): the source app's color rising from a card's foot to 40% of its height, so a clip says
/// where it came from without a band or a border. The sampled icon color is normalized in OKLCH (its hue kept,
/// lightness fixed per appearance, chroma capped) so every app glows at the same strength; a hue near basil (focus) or
/// gold (collections) is muted, and a near-neutral icon draws nothing (falling back to the theme's accent). Both light
/// (lightness 0.64) and dark (lightness 0.47) modes use calibrated chroma/opacity so the glow reads clearly on white
/// and dark card fills alike without taking foot text under 4.5:1 (`CardMetaLineContrastTests`). Views draw `stops`.
public struct CardGlow: Equatable, Sendable {
    /// `RRGGBB`, no `#`.
    public let hex: String
    public let opacity: Double
    public let chroma: Double

    /// Location from the foot (0) toward the top, and the share of `opacity` drawn there.
    public static let stops: [(location: Double, share: Double)] = [(0, 1), (0.15, 0.55), (0.28, 0.18), (0.40, 0)]

    private static let basilHue = 152.0
    private static let goldHue = 90.0

    /// `themeAccentHex` is the glow of a card whose app gives no color (a near-neutral icon, a clip made on the
    /// iPhone, a snippet): the theme's own hue, gently muted, so a theme is felt without saying anything about the
    /// clip (design board 5).
    public static func decide(
        colorHex: String?, themeAccentHex: String? = nil, isDark: Bool, isGlass: Bool, increaseContrast: Bool,
        isSelected: Bool
    )
    -> CardGlow? {
        guard !increaseContrast else { return nil }
        let fromApp = colorHex.flatMap(OKLCH.init(hex:)).flatMap { $0.isVivid ? $0 : nil }
        let fromTheme = themeAccentHex.flatMap(OKLCH.init(hex:)).flatMap { $0.chroma >= 0.02 ? $0 : nil }
        guard let sampled = fromApp ?? fromTheme else { return nil }
        let muted = fromApp == nil || near(sampled.hue, basilHue, within: 22) || near(sampled.hue, goldHue, within: 18)
        let targetChroma = fromApp == nil ? max(sampled.chroma, 0.06) : sampled.chroma
        // In dark a yellow or olive at the glow's lightness is brown, so it keeps only a hint of colour (ADR 0102).
        let darkCap = isDark && (40...110).contains(sampled.hue) ? 0.06 : 1
        let chroma = min(targetChroma, muted ? 0.09 : 0.17, darkCap)
        let base = isGlass ? (isDark ? 0.16 : 0.15) : (isDark ? 0.15 : 0.21)
        let opacity = base * (muted ? 0.85 : 1) * (isSelected ? 0.6 : 1)
        return CardGlow(
            hex: hex(lightness: isDark ? 0.47 : 0.64, chroma: chroma, hue: sampled.hue), opacity: opacity,
            chroma: chroma
        )
    }

    /// The card's ground where the glow is strongest, for checking text on it.
    public func blended(over ground: String) -> String? {
        let base = ground.hasPrefix("#") ? String(ground.dropFirst()) : ground
        return ContrastRatio.blend(hex, over: base, alpha: opacity)
    }

    /// An sRGB color, `RRGGBB`, for an OKLCH lightness, chroma and hue, clipped into the gamut.
    public static func hex(lightness: Double, chroma: Double, hue: Double) -> String {
        OKLCH(lightness: lightness, chroma: chroma, hue: hue).hex
    }

    private static func near(_ hue: Double, _ center: Double, within width: Double) -> Bool {
        abs((hue - center + 540).truncatingRemainder(dividingBy: 360) - 180) <= width
    }
}
