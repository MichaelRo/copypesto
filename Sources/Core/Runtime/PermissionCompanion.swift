// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation

/// When the small panel beside System Settings shows, and what it says. It opens with System Settings, follows its
/// window, steps aside for other apps, and ends when the permission is on, System Settings quits or the person closes
/// it. `ended` is final: nothing brings a closed panel back.
public struct PermissionCompanion: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case opening
        case guiding
        case granted
        case ended
    }

    public enum Settings: Equatable, Sendable {
        case notRunning
        /// `window` is nil while it is minimised or on another Space.
        case running(window: CGRect?, isInFront: Bool)
    }

    static let windowWait: TimeInterval = 4
    static let helpAfter: TimeInterval = 40
    static let grantedStays: TimeInterval = 8

    public private(set) var phase = Phase.opening
    public private(set) var window: CGRect?
    public private(set) var isVisible = false
    public private(set) var offersHelp = false
    private var hasSeenWindow = false
    private var grantedAt: TimeInterval?

    public init() {}

    /// `elapsed` is the time since the panel was asked for.
    public mutating func observe(trusted: Bool, settings: Settings, elapsed: TimeInterval) {
        guard phase != .ended else { return }
        if case let .running(found?, _) = settings {
            window = found
            hasSeenWindow = true
        }
        if trusted || phase == .granted {
            grant(at: elapsed)
        } else {
            guide(settings, elapsed: elapsed)
        }
    }

    public mutating func dismiss() {
        phase = .ended
        isVisible = false
        offersHelp = false
    }

    private mutating func grant(at elapsed: TimeInterval) {
        let since = grantedAt ?? elapsed
        grantedAt = since
        guard elapsed - since < Self.grantedStays else { return dismiss() }
        phase = .granted
        isVisible = true
        offersHelp = false
    }

    private mutating func guide(_ settings: Settings, elapsed: TimeInterval) {
        guard hasSeenWindow || elapsed >= Self.windowWait else { return }
        phase = .guiding
        offersHelp = elapsed >= Self.helpAfter
        switch settings {
        case .notRunning where hasSeenWindow: dismiss()
        case .notRunning: isVisible = true
        case let .running(found, isInFront): isVisible = isInFront && (found != nil || !hasSeenWindow)
        }
    }
}

/// How this macOS asks for Accessibility access. From 27.3 the pane is called System & App Protection Override, its
/// list takes no dropped app, and the + button asks for a second confirmation.
public enum AccessibilityPaneStyle: Equatable, Sendable {
    case list
    case override

    public init(version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) {
        self = (version.majorVersion, version.minorVersion) >= (27, 3) ? .override : .list
    }
}
