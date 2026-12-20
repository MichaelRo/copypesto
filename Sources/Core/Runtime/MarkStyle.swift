// SPDX-License-Identifier: MIT

/// What a person chose for how a card shows its mark (ADR 0015).
public enum MarkStyleChoice: String, CaseIterable, Sendable {
    case tab
    case tint
    case both

    public init(stored: String) {
        self = Self(rawValue: stored) ?? .both
    }

    public var title: String {
        switch self {
        case .tab: String(localized: "Tab")
        case .tint: String(localized: "Tint")
        case .both: String(localized: "Both")
        }
    }
}

/// A card either has text to wash or fills itself with a picture.
public enum MarkCardKind: Equatable, Sendable {
    case textLike
    case media
}

/// Which parts of a mark a card draws (ADR 0015): the tab at its top edge, the dot in its line of facts, and a wash of
/// the mark's color over its fill. The tint is for a text card only, never a picture, a color or a covered card, and
/// stays on selected cards (which already use an accent border and checkmark); a card with no tint always has its tab,
/// so a marked card is never unmarked. The dot steps aside where the tab and the tint both show, except under
/// Differentiate Without Color, where its shape is the one part that does not rely on color (ADR 0015).
public struct MarkStyle: Equatable, Sendable {
    public let showsTab: Bool
    public let showsDot: Bool
    public let showsTint: Bool

    public init(showsTab: Bool, showsDot: Bool, showsTint: Bool) {
        self.showsTab = showsTab
        self.showsDot = showsDot
        self.showsTint = showsTint
    }

    /// The two system settings the rule reads.
    public struct Accessibility: Equatable, Sendable {
        public var increaseContrast: Bool
        public var differentiateWithoutColor: Bool

        public init(increaseContrast: Bool, differentiateWithoutColor: Bool) {
            self.increaseContrast = increaseContrast
            self.differentiateWithoutColor = differentiateWithoutColor
        }
    }

    public static func decide(
        choice: MarkStyleChoice, kind: MarkCardKind, isSelected _: Bool, isCovered: Bool, accessibility: Accessibility
    )
    -> MarkStyle {
        let tintable = kind == .textLike && !isCovered
        let tint = tintable && choice != .tab
        let tab = !tint || choice != .tint || accessibility.increaseContrast
        let dot = accessibility.differentiateWithoutColor || !(tab && tint)
        return MarkStyle(showsTab: tab, showsDot: dot, showsTint: tint)
    }

    /// A picture, a GIF, a color, a link with its picture, a file's thumbnail and an SVG's drawing are media.
    public static func kind(type: ClipboardType, showsPicture: Bool) -> MarkCardKind {
        type == .image || type == .color || showsPicture ? .media : .textLike
    }

    /// The share of the mark's color laid over a card's fill. Checked on every theme's ground for the card's text and
    /// the mark's own edge (`MarkStyleTests`).
    public static func tintAlpha(dark: Bool) -> Double {
        dark ? 0.10 : 0.12
    }
}
