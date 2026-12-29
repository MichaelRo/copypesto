// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// The welcome (ADR 0012): what Pesto does with the paste permission, then a page to try it and the last choices.
struct OnboardingView: View {
    var appState: AppState
    var size = OnboardingView.windowSize
    /// The permission was on and is gone: the page says that in place of the invitation.
    var lostPermission = false
    @State var movedOn = false
    /// The person went to System Settings from here, so the page says what is still open when they come back.
    @State var askedForAccess = false
    /// The permission was on when the welcome opened, so the page says there is nothing to do.
    @State private var wasAlreadyOn: Bool
    @State private var keyReady: Bool
    @State private var keychainStep: KeychainPageController?
    @State private var isCreatingKey = false
    @State private var keyError: String?
    @State private var retry: (() -> Void)?
    @State private var deferredLoginItem = false
    @State private var offeredDeferredLoginItem = false
    @Environment(\.pestoSurface) private var surface

    static let windowSize = CGSize(width: 520, height: 690)

    init(
        appState: AppState, size: CGSize = OnboardingView.windowSize, lostPermission: Bool = false,
        movedOn: Bool = false, askedForAccess: Bool = false
    ) {
        self.appState = appState
        self.size = size
        self.lostPermission = lostPermission
        _keyReady = State(initialValue: appState.welcomeKeychain == nil && BlobEncryption.isKeyAvailable)
        _movedOn = State(initialValue: movedOn)
        _askedForAccess = State(initialValue: askedForAccess)
        _wasAlreadyOn = State(initialValue: appState.hasAccessibilityPermission)
    }

    private var progress: OnboardingProgress {
        OnboardingProgress(keyReady: keyReady, movedOn: movedOn)
    }

    /// The window's size on a display with this much room: a small one gets a shorter window, not one cut off.
    static func size(in visibleFrame: CGRect?) -> CGSize {
        guard let visibleFrame else { return windowSize }
        return CGSize(width: windowSize.width, height: min(windowSize.height, visibleFrame.height - 16))
    }

    private var access: OnboardingWelcomePage.Access {
        if appState.hasAccessibilityPermission { return wasAlreadyOn ? .alreadyOn : .granted }
        if askedForAccess { return .stillOff }
        return lostPermission ? .lost : .off
    }

    var body: some View {
        ZStack {
            surface.ignoresSafeArea()
            Group {
                switch progress.screen {
                case .welcome:
                    OnboardingWelcomePage(
                        access: access, isCompact: size.height < Self.windowSize.height,
                        keychain: keychainStep, isBusy: isCreatingKey, failure: keyError.map { ($0, { retry?() }) },
                        turnOn: { createKey(then: askForAccess) },
                        goOn: { createKey(then: moveOn) }
                    )
                case .practice:
                    OnboardingPracticePage(
                        appState: appState,
                        deferredLoginItem: $deferredLoginItem,
                        back: stepBack,
                        done: finish
                    )
                }
            }
            .transition(.opacity)
        }
        .frame(width: size.width, height: size.height)
        // The window's own title doesn't satisfy this node's description requirement: the same two-level pattern as
        // OverlayRootView. `.contain`, not `.ignore`, keeps every control reachable.
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Welcome to Pesto")
        .background {
            Button("Close", action: closeWindow)
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .focusable(false)
                .accessibilityHidden(true)
        }
        .onChange(of: appState.hasAccessibilityPermission) { _, granted in
            guard granted else {
                wasAlreadyOn = false
                return
            }
            announceGrant()
            if askedForAccess, progress.screen == .welcome { moveOn() }
        }
        .task { await followPermission() }
        .onDisappear {
            keychainStep?.stop()
            keychainStep = nil
        }
    }

    // MARK: - Moving

    private func askForAccess() {
        askedForAccess = true
        AccessibilityPermission.turnOn()
    }

    private func moveOn() {
        if !appState.hasAccessibilityPermission {
            AppDefaults.store.set(true, for: Setting.declinedAutoPaste)
            PermissionCompanionController.shared.stop()
        }
        // Applied before the switches are drawn: one that changes as the page appears is drawn in the wrong color.
        OnboardingDefaults.applyOnce()
        // Defer SMAppService registration until Done so Page 1->2 never registers a login item before consent.
        let service = LoginItemService()
        let shouldOffer = LaunchMode.current.usesSystemIntegrations
            && LoginItemSetupDefault.shouldEnable(
                status: service.status,
                alreadyOffered: AppDefaults.store.value(for: Setting.loginItemOffered),
                hasOnboarded: AppDefaults.store.value(for: Setting.hasOnboarded)
            )
        deferredLoginItem = shouldOffer
        offeredDeferredLoginItem = shouldOffer
        appState.prepareWelcomeSamples?()
        withAnimation(Motion.animation(.pestoMove)) { movedOn = true }
    }

    private func announceGrant() {
        let on = String(localized: "Accessibility is on. Pesto can paste for you.")
        let back = String(localized: "Press Command Tab to go back to Pesto.")
        let staysInSettings = AssistiveNavigation.isOn && !NSApp.isActive
        Announcer.announce(staysInSettings ? "\(on) \(back)" : on, priority: .high)
    }

    private func stepBack() {
        withAnimation(Motion.animation(.pestoMove)) { movedOn = false }
    }

    private func finish() {
        if offeredDeferredLoginItem {
            if deferredLoginItem {
                LoginItemSetupDefault.applyOnce(service: LoginItemService())
            } else {
                AppDefaults.store.set(true, for: Setting.loginItemOffered)
            }
        }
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

    /// Whether the key can be made now. If not, the page's card has the keychain unlocked first and goes on from there.
    private func openKeychain(_ keychain: KeychainPageController.Asker, then next: @escaping () -> Void) -> Bool {
        let access = keychain.access()
        if access == .ready || access == .absent {
            appState.settleWelcomeKeychain()
            return true
        }
        guard keychainStep == nil else { return false }
        let step = KeychainPageController(access: access, asker: keychain) {
            keychainStep = nil
            createKey(then: next)
        }
        step.watch()
        keychainStep = step
        return false
    }

    /// Both ways off the first page create the key, so macOS's question about the Keychain, if it has one, follows a
    /// click.
    private func createKey(then next: @escaping () -> Void) {
        guard !isCreatingKey else { return }
        guard !keyReady else { return next() }
        if let keychain = appState.welcomeKeychain, !openKeychain(keychain, then: next) { return }
        isCreatingKey = true
        keyError = nil
        retry = { createKey(then: next) }
        Task {
            defer { isCreatingKey = false }
            do {
                _ = try await Task.detached(priority: .userInitiated) { try BlobEncryption().loadOrCreateKey() }.value
                keyReady = true
                next()
            } catch {
                let message = String(
                    localized: """
                    Pesto couldn\u{2019}t create its encryption key in your Keychain, so it can\u{2019}t save clips \
                    yet. If macOS asks, choose Always Allow.
                    """
                )
                keyError = message
                Announcer.announce(message, priority: .high)
            }
        }
    }
}
