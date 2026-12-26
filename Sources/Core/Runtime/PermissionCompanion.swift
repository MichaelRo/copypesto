// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation

/// When the small panel beside System Settings shows, and what it says. It opens with System Settings, follows its
/// window, steps aside for other apps, and ends when the permission is on, System Settings quits, the person closes it
/// or ten minutes pass. `ended` is final: nothing brings a closed panel back. What it says is `stage`, which claims
/// only
/// what Pesto can observe: the list itself is closed to it.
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

    /// What is known about this Mac and the permission before the panel opens.
    public enum History: Equatable, Sendable, CaseIterable {
        /// A new install. macOS lists an app, switched off, when it starts.
        case fresh
        /// Pesto was set up here before it kept a record of the permission, so an old row may be on and worthless.
        case unknown
        /// It was on once: the row may still be there, switched on and worthless.
        case wasOn
    }

    public enum Stage: Equatable, Sendable, CaseIterable {
        /// System Settings did not open.
        case openTheList
        case listedOff
        case findSwitch
        /// The switch may look on without counting.
        case checkSwitch
        /// Something in the list changed, and Pesto is still off.
        case stillOff
        /// It was on a moment ago.
        case turnedOff
        /// The list of macOS 27.3 and later, filled with the + button.
        case add
        case granted
        case alreadyOn
    }

    static let windowWait: TimeInterval = 4
    /// A grant changes the list too, and counts a moment later.
    static let changeSettles: TimeInterval = 1.5
    static let helpAfter: TimeInterval = 40
    static let grantedStays: TimeInterval = 8
    static let givesUpAfter: TimeInterval = 600

    public private(set) var phase = Phase.opening
    public private(set) var window: CGRect?
    public private(set) var isVisible = false
    public private(set) var stage: Stage
    /// The advice for a switch that is on and does not count, beside the steps.
    public private(set) var offersHelp = false
    private let history: History
    private let style: AccessibilityPaneStyle
    private var hasSeenWindow = false
    private var settingsRan = false
    private var wasAlreadyOn = false
    private var wasTurnedOff = false
    private var grantedAt: TimeInterval?
    private var listChangedAt: TimeInterval?

    public init(history: History = .fresh, style: AccessibilityPaneStyle = .list) {
        self.history = history
        self.style = style
        stage = .openTheList
        stage = waitingStage(elapsed: 0)
    }

    /// macOS said that some app's Accessibility access changed. It does not say whose.
    public mutating func listChanged(elapsed: TimeInterval) {
        if phase == .guiding { listChangedAt = elapsed }
    }

    /// `elapsed` is the time since the panel was asked for.
    public mutating func observe(trusted: Bool, settings: Settings, elapsed: TimeInterval) {
        guard phase != .ended else { return }
        if case let .running(found, _) = settings {
            settingsRan = true
            if let found {
                window = found
                hasSeenWindow = true
            }
        }
        if trusted, phase == .opening { wasAlreadyOn = true }
        if trusted {
            grant(at: elapsed)
        } else {
            if phase == .granted { takeBack() }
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
        stage = wasAlreadyOn ? .alreadyOn : .granted
        isVisible = true
        offersHelp = false
    }

    private mutating func takeBack() {
        wasTurnedOff = true
        wasAlreadyOn = false
        grantedAt = nil
        listChangedAt = nil
    }

    private mutating func guide(_ settings: Settings, elapsed: TimeInterval) {
        guard elapsed < Self.givesUpAfter else { return dismiss() }
        guard hasSeenWindow || wasTurnedOff || elapsed >= Self.windowWait else { return }
        phase = .guiding
        offersHelp = needsHelp(elapsed: elapsed)
        stage = waitingStage(elapsed: elapsed)
        switch settings {
        case .notRunning where hasSeenWindow: dismiss()
        case .notRunning: isVisible = true
        case let .running(found, isInFront): isVisible = isInFront && (found != nil || !hasSeenWindow)
        }
    }

    /// A change to the list starts the wait again: the person is at work there, perhaps on this very advice.
    private func needsHelp(elapsed: TimeInterval) -> Bool {
        guard settingsRan, !wasTurnedOff else { return false }
        return (history == .wasOn && listChangedAt == nil) || elapsed - (listChangedAt ?? 0) >= Self.helpAfter
    }

    private func waitingStage(elapsed: TimeInterval) -> Stage {
        if phase == .guiding, !settingsRan { return .openTheList }
        if wasTurnedOff { return .turnedOff }
        if let listChangedAt, elapsed - listChangedAt >= Self.changeSettles { return .stillOff }
        guard style == .list else { return .add }
        if offersHelp { return .checkSwitch }
        return history == .fresh ? .listedOff : .findSwitch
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
