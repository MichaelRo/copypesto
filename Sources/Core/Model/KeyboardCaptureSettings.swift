// SPDX-License-Identifier: MIT

/// What the keyboard does with a copy made while it is open: nothing, or save it at once (iOS then asks unless Pesto
/// may paste from other apps). ADR 0119 retired the Save Button; a stored or sealed "button" reads as off.
public enum KeyboardCaptureMode: String, Codable, CaseIterable, Sendable {
    case off
    case automatic

    public init(stored: String) {
        self = Self(rawValue: stored) ?? .off
    }

    public init(from decoder: any Decoder) throws {
        try self.init(stored: decoder.singleValueContainer().decode(String.self))
    }

    public var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .automatic: String(localized: "Automatically")
        }
    }
}

/// The app's capture choices, carried to the keyboard inside the sealed quick-insert set.
public struct KeyboardCaptureSettings: Codable, Equatable, Sendable {
    public let mode: KeyboardCaptureMode
    /// Keep a copy that came from another device (Universal Clipboard), as `Setting.keepsRemoteCopies` says.
    public let keepsRemoteCopies: Bool

    public init(mode: KeyboardCaptureMode, keepsRemoteCopies: Bool) {
        self.mode = mode
        self.keepsRemoteCopies = keepsRemoteCopies
    }

    public static let off = KeyboardCaptureSettings(mode: .off, keepsRemoteCopies: false)
}
