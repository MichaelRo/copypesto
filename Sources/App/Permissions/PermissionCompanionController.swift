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
    /// Long enough to read that it worked before the welcome comes forward.
    private static let successRests: TimeInterval = 1.5

    /// Set by the app delegate.
    var onGranted: (() -> Void)?
    var isWelcomeOpen: () -> Bool = { false }
    var returnToWelcome: (() -> Void)?

    private var companion = PermissionCompanion()
    private var settingsWindow = SystemSettingsWindow()
    private var panel: PermissionCompanionPanel?
    private let model = PermissionCompanionModel()
    private var watch: Task<Void, Never>?
    private var grantedAt: TimeInterval?

    var isRunning: Bool {
        watch != nil
    }

    func start() {
        stop()
        companion = PermissionCompanion()
        settingsWindow = SystemSettingsWindow()
        grantedAt = nil
        let started = ContinuousClock.now
        watch = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.step(elapsed: started.duration(to: .now) / .seconds(1)) else { return }
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    func stop() {
        watch?.cancel()
        watch = nil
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
        if companion.phase == .granted, before != .granted {
            grantedAt = elapsed
            onGranted?()
        }
        guard companion.phase != .ended else {
            stop()
            return false
        }
        if let grantedAt, elapsed - grantedAt >= Self.successRests, isWelcomeOpen(), SystemSettingsWindow.isInFront {
            leaveForWelcome()
            return false
        }
        show()
        return true
    }

    private func show() {
        guard companion.isVisible else {
            panel?.orderOut(nil)
            return
        }
        model.update(
            isGranted: companion.phase == .granted, offersHelp: companion.offersHelp, isWelcomeOpen: isWelcomeOpen()
        )
        let panel = panel ?? makePanel()
        self.panel = panel
        place(panel)
        if !panel.isVisible { panel.appear() }
    }

    private func makePanel() -> PermissionCompanionPanel {
        PermissionCompanionPanel(content: PermissionCompanionView(
            model: model,
            close: { [weak self] in self?.dismiss() },
            backToPesto: { [weak self] in self?.leaveForWelcome() }
        ))
    }

    private func place(_ panel: PermissionCompanionPanel) {
        let screens = NSScreen.screens
        let own = TargetScreen.current().flatMap { screens.firstIndex(of: $0) } ?? 0
        let frame = CompanionPlacement.frame(
            panel: model.size, beside: companion.window, visibleFrames: screens.map(\.visibleFrame),
            fallbackScreen: own
        )
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }
}
