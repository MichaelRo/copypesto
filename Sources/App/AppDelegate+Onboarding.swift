// SPDX-License-Identifier: MIT
import AppKit
import os
import PestoCore
import SwiftUI

extension AppDelegate {
    func applyOnboardingGate() {
        forgetDeclinedAutoPasteIfTrusted()
        switch OnboardingGate.action(
            keyAvailable: BlobEncryption.isKeyAvailable,
            hasOnboarded: AppDefaults.store.value(for: Setting.hasOnboarded),
            accessibilityTrusted: AccessibilityAccess.isTrusted,
            declinedAutoPaste: AppDefaults.store.value(for: Setting.declinedAutoPaste)
        ) {
        case .showOnboarding:
            showOnboarding()
        case .promptForAccessibility:
            // Already onboarded but Accessibility was revoked or the signature changed: onboarding shows only the steps
            // still open (the Keychain key is ready), so the system dialog comes after the explanation, not cold.
            showAccessibilityStepOncePerVersion()
        case .nothing:
            break
        }
    }

    func showOnboarding() {
        if let existing = onboardingWindow, existing.isVisible {
            bringToFront(existing)
            return
        }
        let onboarding = NSWindow(
            contentRect: NSRect(origin: .zero, size: OnboardingView.windowSize),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        onboarding.isReleasedWhenClosed = false
        onboarding.identifier = NSUserInterfaceItemIdentifier(AccessibilityID.onboardingWindow)
        onboarding.titlebarAppearsTransparent = true
        onboarding.titleVisibility = .hidden
        // `titleVisibility = .hidden` also leaves the window with no accessible name; setting `title`
        // still gives VoiceOver one and stays invisible on screen.
        onboarding.title = String(localized: "Welcome to Pesto")
        onboarding.isMovableByWindowBackground = true
        onboarding.center()
        let onboardingHosting = SafeHostingView(pesto: OnboardingView(appState: appState))
        // The window's title and the SwiftUI root's own accessibilityLabel each satisfy their own
        // level; the hosting view sits between them as its own AX node and needs a label too — same
        // pattern as OverlayWindowController's hostingView.
        onboardingHosting.setAccessibilityLabel(String(localized: "Welcome to Pesto"))
        onboarding.contentView = onboardingHosting
        onboardingWindow = onboarding
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: onboarding, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onboardingWindow = nil
                self?.appState.isWelcomeOpen = false
                self?.updateActivationPolicy()
            }
        }
        appState.isWelcomeOpen = true
        appState.recheckAccessibility()
        NSApp.setActivationPolicy(.regular)
        bringToFront(onboarding)
    }

    func connectWelcome() {
        appState.prepareWelcomeSamples = { [weak self] in self?.seedFirstRunSamples() }
        appState.onboardingCompleted = { [weak self] in
            self?.seedFirstRunSamples()
            self?.appState.refreshImportOffer()
        }
        connectPermissionCompanion()
    }

    /// One watcher for the grant, whoever asked for it: everything that waits for the permission starts here, with no
    /// restart.
    func connectPermissionCompanion() {
        let companion = PermissionCompanionController.shared
        companion.isWelcomeOpen = { [weak self] in self?.appState.isWelcomeOpen == true }
        companion.returnToWelcome = { [weak self] in
            guard let self, let window = onboardingWindow else { return }
            bringToFront(window)
            appState.welcomePractice.requestFocus()
        }
        companion.onGranted = { [weak self] in
            self?.forgetDeclinedAutoPasteIfTrusted()
            self?.appState.recheckAccessibility()
            self?.applyDoubleCopySetting()
        }
    }

    private func forgetDeclinedAutoPasteIfTrusted() {
        guard AccessibilityAccess.isTrusted, AppDefaults.store.value(for: Setting.declinedAutoPaste) else { return }
        AppDefaults.store.set(false, for: Setting.declinedAutoPaste)
    }

    /// The shelf was opened over the practice page: Pesto is in front, so there is no other app to paste into.
    var pastesIntoWelcome: Bool {
        appState.welcomePractice.isShowing && appState.pasteCoordinator.focusRestoration.capturedTarget == nil
    }

    /// Without the permission the clip only goes on the clipboard, as anywhere else, and the page's fourth step says
    /// what is left to do, so no toast is shown.
    func practicePaste(_ payload: PasteCoordinator.PayloadKind) -> PasteCoordinator.Outcome? {
        onboardingWindow?.makeKeyAndOrderFront(nil)
        guard AccessibilityAccess.isTrusted else {
            appState.welcomePractice.requestFocus()
            return nil
        }
        switch payload {
        case let .text(text), let .richText(text): appState.welcomePractice.land(text)
        case .nonText: appState.welcomePractice.land(nil)
        }
        return .writtenViaAccessibility
    }
}
