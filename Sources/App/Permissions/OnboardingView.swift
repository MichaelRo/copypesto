// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// The welcome (ADR 0012): what Pesto does with the paste permission, then a page to try it and the last choices.
struct OnboardingView: View {
    var appState: AppState
    @State var movedOn = false
    /// The person went to System Settings from here, so the page says what is still open when they come back.
    @State var askedForAccess = false
    @State private var keyReady = BlobEncryption.isKeyAvailable
    @State private var isCreatingKey = false
    @State private var keyError: String?
    @State private var loginItemChange: LoginItemChange?
    @Environment(\.pestoSurface) private var surface

    static let windowSize = CGSize(width: 520, height: 690)

    private var progress: OnboardingProgress {
        OnboardingProgress(keyReady: keyReady, movedOn: movedOn)
    }

    static var shortcutLabel: String {
        HotkeyDescription.overlay(
            storedKeyCode: AppDefaults.store.value(for: Setting.overlayHotkeyKeyCode),
            storedModifiers: AppDefaults.store.value(for: Setting.overlayHotkeyModifiers)
        )
    }

    var body: some View {
        ZStack {
            surface.ignoresSafeArea()
            Group {
                switch progress.screen {
                case .welcome:
                    OnboardingWelcomePage(
                        isGranted: appState.hasAccessibilityPermission, askedForAccess: askedForAccess,
                        isBusy: isCreatingKey, error: keyError,
                        turnOn: { createKey(then: askForAccess) },
                        goOn: { createKey(then: moveOn) }
                    )
                case .practice:
                    OnboardingPracticePage(
                        appState: appState, loginItemChange: loginItemChange, back: stepBack, done: finish
                    )
                }
            }
            .transition(.opacity)
        }
        .frame(width: Self.windowSize.width, height: Self.windowSize.height)
        // The window's own title doesn't satisfy this node's description requirement: the same two-level pattern as
        // OverlayRootView. `.contain`, not `.ignore`, keeps every control reachable.
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Welcome to Pesto")
        .background {
            Button("Close", action: closeWindow)
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .onChange(of: appState.hasAccessibilityPermission) { _, granted in
            guard granted else { return }
            Announcer.announce(String(localized: "Accessibility is on. Pesto can paste for you."))
            if askedForAccess, progress.screen == .welcome { moveOn() }
        }
        .task { await followPermission() }
    }

    // MARK: - Moving

    private func askForAccess() {
        askedForAccess = true
        AccessibilityPermission.turnOn()
    }

    private func moveOn() {
        if !appState.hasAccessibilityPermission { AppDefaults.store.set(true, for: Setting.declinedAutoPaste) }
        // Applied before the switches are drawn: one that changes as the page appears is drawn in the wrong color.
        OnboardingDefaults.applyOnce()
        loginItemChange = LoginItemSetupDefault.applyOnce(service: LoginItemService())
        appState.prepareWelcomeSamples?()
        withAnimation(Motion.animation(.pestoMove)) { movedOn = true }
    }

    private func stepBack() {
        withAnimation(Motion.animation(.pestoMove)) { movedOn = false }
    }

    private func finish() {
        AppDefaults.store.set(true, for: Setting.hasOnboarded)
        appState.onboardingCompleted?()
        closeWindow()
    }

    private func closeWindow() {
        NSApp.windows.first { $0.identifier?.rawValue == AccessibilityID.onboardingWindow }?.close()
    }

    // MARK: - Work

    /// The system's permission changes in another process and says nothing, so it is read once a second while the
    /// welcome is open.
    private func followPermission() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            appState.recheckAccessibility()
        }
    }

    /// Both ways off the first page create the key, so macOS's question about the Keychain, if it has one, follows a
    /// click.
    private func createKey(then next: @escaping () -> Void) {
        guard !isCreatingKey else { return }
        guard !keyReady else { return next() }
        isCreatingKey = true
        keyError = nil
        Task {
            defer { isCreatingKey = false }
            do {
                _ = try BlobEncryption().loadOrCreateKey()
                keyReady = true
                next()
            } catch {
                let message = String(localized: "Couldn\u{2019}t create the encryption key in your Keychain.")
                keyError = message
                Announcer.announce(message, priority: .high)
            }
        }
    }
}
