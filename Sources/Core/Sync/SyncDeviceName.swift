// SPDX-License-Identifier: MIT
import Foundation

/// A device's name as Pesto shows it (ADR 0121). The name is the other device's own claim, read from the untrusted
/// folder, so it is shown without control, format or bidi characters (a right-to-left override can make one name read
/// as another), on one line and capped.
public enum SyncDeviceName {
    public static let maxLength = 64
    public static var unnamed: String {
        String(localized: "Unnamed Device")
    }

    /// The shown name in curly quotes, isolated so a right-to-left name cannot reorder the sentence around it.
    public static func quoted(_ name: String) -> String {
        "\u{201C}\u{2068}\(shown(name))\u{2069}\u{201D}"
    }

    /// The shown name isolated without quotes, for a list row (ADR 0122).
    public static func isolated(_ name: String) -> String {
        "\u{2068}\(shown(name))\u{2069}"
    }

    public static func shown(_ name: String) -> String {
        let kept = name.precomposedStringWithCanonicalMapping.unicodeScalars.map { scalar -> String in
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator:
                " "
            case .format, .surrogate, .privateUse, .unassigned:
                ""
            default:
                String(scalar)
            }
        }.joined()
        let words = kept.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !words.isEmpty else { return unnamed }
        return String(words.prefix(maxLength))
    }
}
