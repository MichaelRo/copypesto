// SPDX-License-Identifier: MIT

/// What a card draws for its mark (ADR 0089): a short tab flush with its top edge, for finding marked clips along a
/// row, and a dot in the line of facts, which becomes a shape under Differentiate Without Color.
public struct CardMarkDisplay: Equatable, Sendable {
    public let mark: ClipMark
    public let usesShape: Bool
    public let isHighContrast: Bool

    /// nil for no mark, or one this version does not know.
    public init?(mark: ClipMark?, differentiateWithoutColor: Bool, increaseContrast: Bool) {
        guard let mark, mark.isKnown else { return nil }
        self.mark = mark
        usesShape = differentiateWithoutColor
        isHighContrast = increaseContrast
    }

    public static let tabWidth = 28.0
    public static let tabInset = 12.0

    public var tabHeight: Double {
        isHighContrast ? 4 : 3
    }

    /// The line in the card's own ground that keeps a tab apart from a picture or a color under it.
    public var tabSeparator: Double {
        isHighContrast ? 1 : 0.75
    }

    public var dotDiameter: Double {
        isHighContrast ? 11 : 10
    }

    public var ringWidth: Double {
        isHighContrast ? 1 : 1.25
    }

    /// On a card too narrow for everything, the dot gives way before the age: the tab still says the color. Under
    /// Differentiate Without Color the dot's shape is the one sign that is not a color, so it stays.
    public var givesWayWhenNarrow: Bool {
        !usesShape
    }

    public var spoken: String {
        String(localized: "colored \(mark.name?.lowercased() ?? mark.rawValue)")
    }
}
