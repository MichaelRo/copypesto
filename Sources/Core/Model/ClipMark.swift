// SPDX-License-Identifier: MIT
import Foundation

/// A color a person marks a clip with (ADR 0089), named by color as Finder tags are: what each one means is theirs.
/// Stored by name, synced and backed up. A name this version does not know (a mark a later version adds) is kept as it
/// is, so an edit made here never drops it, and is not shown.
public struct ClipMark: RawRepresentable, Codable, Hashable, Sendable, CaseIterable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let red = ClipMark(rawValue: "red")
    public static let orange = ClipMark(rawValue: "orange")
    public static let yellow = ClipMark(rawValue: "yellow")
    public static let green = ClipMark(rawValue: "green")
    public static let blue = ClipMark(rawValue: "blue")
    public static let purple = ClipMark(rawValue: "purple")
    public static let pink = ClipMark(rawValue: "pink")
    public static let teal = ClipMark(rawValue: "teal")
    public static let brown = ClipMark(rawValue: "brown")
    public static let graphite = ClipMark(rawValue: "graphite")

    /// The marks this version offers and draws, in menu order. Stored names: never rename one.
    public static let allCases: [ClipMark] = [
        .red, .orange, .yellow, .green, .blue, .purple, .pink, .teal, .brown, .graphite
    ]

    /// What choosing `chosen` in a Mark menu gives every clip it is for: the color, unless every one of them already
    /// has it, which takes it off. A selection with one red clip among others is marked red, never cleared.
    public static func choosing(_ chosen: ClipMark, over current: [ClipMark?]) -> ClipMark? {
        !current.isEmpty && current.allSatisfy { $0 == chosen } ? nil : chosen
    }

    public var isKnown: Bool {
        Self.allCases.contains(self)
    }

    /// The color's name as a menu, a rule and VoiceOver say it; nil for a mark this version does not know.
    public var name: String? {
        switch self {
        case .red: String(localized: "Red")
        case .orange: String(localized: "Orange")
        case .yellow: String(localized: "Yellow")
        case .green: String(localized: "Green")
        case .blue: String(localized: "Blue")
        case .purple: String(localized: "Purple")
        case .pink: String(localized: "Pink")
        case .teal: String(localized: "Teal")
        case .brown: String(localized: "Brown")
        case .graphite: String(localized: "Graphite")
        default: nil
        }
    }
}
