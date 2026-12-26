// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// Runs the panel beside System Settings: watches the window and the permission four times a second while it is up,
/// and stops with it. It never clicks or types in System Settings.
@MainActor
final class PermissionCompanionController {
    static let shared = PermissionCompanionController()

    private static let interval = Duration.milliseconds(250)
    /// macOS posts it when any app's Accessibility access changes.
    private static let listChanged = Notification.Name("com.apple.accessibility.api")
    /// Long enough to read that it worked before the welcome comes forward.
    private static let successRests: TimeInterval = 1.5

    /// Set by the app delegate.
    var onAccessChanged: (() -> Void)?
    var isWelcomeOpen: () -> Bool = { false }
    var returnToWelcome: (() -> Void)?

    private var companion = PermissionCompanion()
    private var settingsWindow = SystemSettingsWindow()
    private var panel: PermissionCompanionPanel?
    private let model = PermissionCompanionModel()
    private var watch: Task<Void, Never>?
    private var grantedAt: TimeInterval?
    private var listWatch: Task<Void, Never>?
    /// Where the panel was last put. Found somewhere else, the person dragged it, and it stays where they left it.
    private var placed: CGRect?
    private var wasDragged = false

    var isRunning: Bool {
        watch != nil
    }

    func start() {
        stop()
        companion = PermissionCompanion(history: Self.history, style: AccessibilityPaneStyle())
        settingsWindow = SystemSettingsWindow()
        grantedAt = nil
        placed = nil
        wasDragged = false
        let started = ContinuousClock.now
        watch = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.step(elapsed: started.duration(to: .now) / .seconds(1)) else { return }
                try? await Task.sleep(for: Self.interval)
            }
        }
        listWatch = Task { [weak self] in
            for await _ in DistributedNotificationCenter.default().notifications(named: Self.listChanged)
                .map({ _ in })
            {
                self?.companion.listChanged(elapsed: started.duration(to: .now) / .seconds(1))
            }
        }
    }

    private static var history: PermissionCompanion.History {
        if AppDefaults.store.value(for: Setting.hadAccessibility) { return .wasOn }
        return AppDefaults.store.value(for: Setting.hasOnboarded) ? .unknown : .fresh
    }

    func stop() {
        watch?.cancel()
        watch = nil
        listWatch?.cancel()
        listWatch = nil
        panel?.orderOut(nil)
        panel = nil
    }

    private func dismiss() {
        companion.dismiss()
        stop()
    }

    private func leaveForWelcome() {
        dismiss()
        returnToWelcome?()
    }

    /// Returns false once there is nothing left to watch.
    private func step(elapsed: TimeInterval) -> Bool {
        let before = companion.phase
        companion.observe(
            trusted: AccessibilityAccess.isTrusted, settings: settingsWindow.observe(), elapsed: elapsed
        )
        if (companion.phase == .granted) != (before == .granted) {
            grantedAt = companion.phase == .granted ? elapsed : nil
            onAccessChanged?()
        }
        guard companion.phase != .ended else {
            stop()
            return false
        }
        if let grantedAt, elapsed - grantedAt >= Self.successRests, returnsByItself {
            leaveForWelcome()
            return false
        }
        show()
        return true
    }

    /// Only from System Settings, and never for someone whose place VoiceOver or Switch Control keeps.
    private var returnsByItself: Bool {
        companion.phase == .granted && isWelcomeOpen() && SystemSettingsWindow.isInFront && !AssistiveNavigation.isOn
    }

    private func show() {
        guard companion.isVisible else {
            panel?.orderOut(nil)
            return
        }
        model.update(
            stage: companion.stage, offersHelp: companion.offersHelp, isWelcomeOpen: isWelcomeOpen(),
            returnsByItself: returnsByItself
        )
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.contentView?.layoutSubtreeIfNeeded()
        place(panel)
        if !panel.isVisible { panel.appear() }
    }

    private func makePanel() -> PermissionCompanionPanel {
        // After the layout pass that measured it, not inside.
        model.resized = { [weak self] in
            Task { @MainActor in self?.placeAgain() }
        }
        return PermissionCompanionPanel(
            content: PermissionCompanionView(
                model: model,
                openSettings: AccessibilityPermission.openList,
                close: { [weak self] in self?.dismiss() },
                backToPesto: { [weak self] in self?.leaveForWelcome() }
            ),
            onCancel: { [weak self] in self?.dismiss() }
        )
    }

    private func placeAgain() {
        if let panel, panel.isVisible { place(panel) }
    }

    private func place(_ panel: PermissionCompanionPanel) {
        if let placed, panel.frame.origin != placed.origin { wasDragged = true }
        let frame = wasDragged ? grown(panel.frame) : besideSettings()
        if panel.frame != frame {
            panel.setFrame(frame, display: true)
            panel.invalidateShadow()
        }
        placed = panel.frame
    }

    private func grown(_ frame: CGRect) -> CGRect {
        CGRect(
            x: frame.minX, y: frame.maxY - model.size.height, width: model.size.width, height: model.size.height
        )
    }

    private func besideSettings() -> CGRect {
        let screens = NSScreen.screens
        let own = TargetScreen.current().flatMap { screens.firstIndex(of: $0) } ?? 0
        return CompanionPlacement.frame(
            panel: model.size, beside: companion.window, visibleFrames: screens.map(\.visibleFrame),
            fallbackScreen: own
        )
    }
}
