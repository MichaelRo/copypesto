// SPDX-License-Identifier: MIT

/// The surface-harmonized ground under text laid over a picture (the line of facts, a rich link's title), and the
/// arithmetic that keeps that text readable over the worst-case picture (pure white in dark appearance, pure black in
/// light appearance). A picture card has no header and no scrim since ADR 0015; what is left is the pill ground and the
/// link picture's gradient.
public enum PictureScrim {
    public static let topOpacity = 0.94
    public static let headerBottomOpacity = 0.88
    /// Normalized bottom-up stop where a link-picture scrim stays at `headerBottomOpacity` before fading out,
    /// covering the full 2-line title + site-name band for >= 4.5:1 WCAG AA contrast over pure black/white artwork
    /// (M12).
    public static let linkScrimSolidStop = 0.72
    public static let nameOpacity = 1.0
    public static let ageOpacity = 0.88
    public static let pillOpacity = 0.88
    public static let badgeOpacity = 1.0

    /// WCAG contrast of `textHex` at `textOpacity` over a picture covered by `coverHex` at `coverOpacity`.
    public static func worstCaseContrast(
        coverHex: String = BrandPalette.darkSurface,
        coverOpacity: Double = headerBottomOpacity,
        textHex: String = "FFFFFF",
        textOpacity: Double,
        pictureIsBright: Bool = true
    )
    -> Double {
        let pictureHex = pictureIsBright ? "FFFFFF" : "000000"
        let groundHex = ContrastRatio.blend(coverHex, over: pictureHex, alpha: coverOpacity)
        let drawnTextHex = ContrastRatio.blend(textHex, over: groundHex, alpha: textOpacity)
        return ContrastRatio.between(drawnTextHex, groundHex)
    }
}
