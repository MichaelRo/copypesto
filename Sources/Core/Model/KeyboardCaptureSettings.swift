// SPDX-License-Identifier: MIT

/// What the keyboard does with a copy made while it is open (ADR 0104): nothing, offer Apple's Paste button, or save it
/// at once (iOS then asks unless Pesto may paste from other apps).
public enum KeyboardCaptureMode: String, Codable, CaseIterable, Sendable {
    case off
    case button
    case automatic

    public init(stored: String) {
        switch Self(rawValue: stored) {
        case .automatic:
            self = .automatic
        case .off, .button, nil:
            self = .button
        }
    }

    public var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .button: String(localized: "Save Button")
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
