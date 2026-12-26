// SPDX-License-Identifier: MIT
import AppKit
import os
import PestoCore
import SwiftUI

extension AppDelegate {
    func applyOnboardingGate() {
        noteAccessibilityIfTrusted()
        switch OnboardingGate.action(
            keyAvailable: BlobEncryption.isKeyAvailable,
            hasOnboarded: AppDefaults.store.value(for: Setting.hasOnboarded),
            accessibilityTrusted: AccessibilityAccess.isTrusted,
            declinedAutoPaste: AppDefaults.store.value(for: Setting.declinedAutoPaste)
        ) {
        case .showOnboarding:
            showOnboarding()
        case .promptForAccessibility:
            // Already onboarded but Accessibility was revoked or the signature changed: the welcome's first page says
            // so and offers it again.
            showAccessibilityStepOncePerVersion()
        case .nothing:
            break
        }
    }

    func showOnboarding(lostPermission: Bool = AppDefaults.store.value(for: Setting.hadAccessibility)) {
        if let existing = onboardingWindow, existing.isVisible {
            bringToFront(existing)
            return
        }
        appState.recheckAccessibility()
        let size = OnboardingView.size(in: NSScreen.main?.visibleFrame)
        let onboarding = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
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
        let onboardingHosting = SafeHostingView(pesto: OnboardingView(
            appState: appState, size: size, lostPermission: lostPermission
        ))
        // The title bar is see-through and the pages leave room for it: counted as well, it would push them down.
        onboardingHosting.safeAreaRegions = []
        // The window's title and the SwiftUI root's own accessibilityLabel each satisfy their own
        // level; the hosting view sits between them as its own AX node and needs a label too — same
        // pattern as OverlayWindowController's hostingView.
        onboardingHosting.setAccessibilityLabel(String(localized: "Welcome to Pesto"))
        // Not the hosting view itself: as the content view it takes room for the title bar on macOS 26 all the same.
        let container = NSView(frame: CGRect(origin: .zero, size: size))
        onboardingHosting.frame = container.bounds
        onboardingHosting.autoresizingMask = [.width, .height]
        container.addSubview(onboardingHosting)
        onboarding.contentView = container
        onboardingWindow = onboarding
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: onboarding, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.welcomeDidClose() }
        }
        appState.isWelcomeOpen = true
        NSApp.setActivationPolicy(.regular)
        bringToFront(onboarding)
    }

    /// Nothing on the second page has to be done, so closing it any way counts as Done. Closing the welcome is also an
    /// answer to the companion while it still waits.
    private func welcomeDidClose() {
        if appState.welcomePractice.isShowing, !AppDefaults.store.value(for: Setting.hasOnboarded) {
            AppDefaults.store.set(true, for: Setting.hasOnboarded)
            appState.onboardingCompleted?()
        }
        appState.welcomePractice.disappear()
        if !AccessibilityAccess.isTrusted { PermissionCompanionController.shared.stop() }
        onboardingWindow = nil
        appState.isWelcomeOpen = false
        updateActivationPolicy()
    }

    func connectWelcome() {
        appState.prepareWelcomeSamples = { [weak self] in
            // The welcome can be opened again from Settings: a history in use gets no samples.
            guard !AppDefaults.store.value(for: Setting.hasOnboarded) else { return }
            self?.seedFirstRunSamples()
        }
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
            if !AssistiveNavigation.isOn { appState.welcomePractice.requestFocus() }
        }
        companion.onAccessChanged = { [weak self] in
            self?.noteAccessibilityIfTrusted()
            self?.appState.recheckAccessibility()
            self?.applyDoubleCopySetting()
        }
    }

    private func noteAccessibilityIfTrusted() {
        guard AccessibilityAccess.isTrusted else { return }
        AppDefaults.store.set(true, for: Setting.hadAccessibility)
        AppDefaults.store.set(false, for: Setting.declinedAutoPaste)
    }

    var pastesIntoWelcome: Bool {
        let front = NSApp.orderedWindows.first { $0.isVisible && $0.level == .normal }
        return appState.welcomePractice.takesClip(
            hasTarget: appState.pasteCoordinator.focusRestoration.capturedTarget != nil,
            isInFront: front != nil && front === onboardingWindow
        )
    }

    /// Without the permission the clip only goes on the clipboard, as anywhere else, and the page's fourth step says
    /// what is left to do, so no toast is shown.
    func practicePaste(_ payload: PasteCoordinator.PayloadKind) -> PasteCoordinator.Outcome? {
        onboardingWindow?.makeKeyAndOrderFront(nil)
        guard AccessibilityAccess.isTrusted else {
            appState.welcomePractice.pick()
            Announcer.announce(String(localized: "Copied. Press Command V to paste."), priority: .high)
            return nil
        }
        appState.welcomePractice.land(practiceClip(payload))
        return .writtenViaAccessibility
    }

    private func practiceClip(_ payload: PasteCoordinator.PayloadKind) -> WelcomePractice.Clip {
        guard !isContentCoveredNow, !AppState.isProtected(AppPasteboard.general) else { return .covered }
        return switch payload {
        case let .text(text), let .richText(text): .text(text)
        case .nonText: .withoutText
        }
    }
}
