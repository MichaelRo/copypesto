// SPDX-License-Identifier: MIT
import Foundation

/// How tall the iOS keyboard is and how large its clip cards are (chosen in iOS Settings -> Clipboard, AutoFill &
/// keyboard, or inside the keyboard itself). System, the default, is the system keyboard's own height.
public enum KeyboardSize: String, Codable, CaseIterable, Sendable {
    case small
    case system
    case large

    /// Medium, dropped in ADR 0115, reads as System wherever it was stored: the setting, the shared record and the set.
    public init?(rawValue: String) {
        switch rawValue {
        case "small": self = .small
        case "system", "medium": self = .system
        case "large": self = .large
        default: return nil
        }
    }

    public var shortLabel: String {
        switch self {
        case .small: "S"
        case .large: "L"
        case .system: "Auto"
        }
    }

    public var displayName: String {
        switch self {
        case .small: String(localized: "Small")
        case .large: String(localized: "Large")
        case .system: String(localized: "System")
        }
    }
}
