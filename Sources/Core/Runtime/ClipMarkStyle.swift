// SPDX-License-Identifier: MIT

/// How a clip's mark is drawn (ADR 0089, ADR 0095): one color per appearance, drawn as a circle, and a shape for
/// Differentiate Without Color. Every
/// color reads at 3:1 on every theme's ground (a mark is a graphic, WCAG 1.4.11), except light Yellow, which no yellow
/// can reach on a light ground and which carries a dark stroke instead.
public enum ClipMarkStyle {
    public enum Shape: String, CaseIterable, Sendable {
        case circle, triangle, square, diamond, hexagon, star, heart, drop, cross, crescent
    }

    public static let strokeHex = "6B5E00"

    /// nil for a mark this version does not know: it is kept, never drawn.
    public static func hex(_ mark: ClipMark, dark: Bool) -> String? {
        switch mark {
        case .red: dark ? "FF7979" : "C90D23"
        case .orange: dark ? "FFA14B" : "B85A00"
        case .yellow: dark ? "F7E04F" : "EEDA37"
        case .green: dark ? "66D45C" : "317F04"
        case .blue: dark ? "5ABDF2" : "1A73D5"
        case .purple: dark ? "C583F3" : "852FBC"
        case .pink: dark ? "FF8DC0" : "CC2F7C"
        case .teal: dark ? "4FD6C8" : "0B7E7A"
        case .brown: dark ? "B98A62" : "7A4B22"
        case .graphite: dark ? "A1A5AB" : "4D535B"
        default: nil
        }
    }

    public static func needsStroke(_ mark: ClipMark, dark: Bool) -> Bool {
        mark == .yellow && !dark
    }

    public static func shape(_ mark: ClipMark) -> Shape? {
        switch mark {
        case .red: .circle
        case .orange: .triangle
        case .yellow: .square
        case .green: .diamond
        case .blue: .hexagon
        case .purple: .star
        case .pink: .heart
        case .teal: .drop
        case .brown: .cross
        case .graphite: .crescent
        default: nil
        }
    }
}
