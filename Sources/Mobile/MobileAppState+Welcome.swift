// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// The first-run welcome (ADR 0012): shown once over the library, again only when Settings asks, and never in a test
/// or UI-test launch unless it is asked for.
extension MobileAppState {
    /// True when the one-time first-run welcome is about to present on launch, so `LibraryRootView` and `LibraryGrid`
    /// suppress the brief empty-bar loading spinner behind it (UX-6).
    func willPresentWelcomeOnFirstLaunch(
        defaults: UserDefaults = AppDefaults.store, isLive: Bool = LaunchMode.current == .normal
    )
    -> Bool {
        guard isLive || defaults.value(for: Setting.uitestShowsWelcome) else { return false }
        return !showsWelcome && !isHistoryLocked && keyRecoveryState == nil && !defaults
            .value(for: Setting.welcomeShown)
    }

    func presentWelcomeOnFirstLaunch(
        defaults: UserDefaults = AppDefaults.store, isLive: Bool = LaunchMode.current == .normal
    ) {
        guard isLive || defaults.value(for: Setting.uitestShowsWelcome) else { return }
        guard !showsWelcome, !isHistoryLocked, keyRecoveryState == nil,
              !defaults.value(for: Setting.welcomeShown) else
        {
            return
        }
        // A new install starts on Open. The key's own default stays Copy, so an update never changes a tap.
        if !defaults.hasValue(for: Setting.cardTapAction) {
            defaults.set(CardTapAction.open.rawValue, for: Setting.cardTapAction)
        }
        defaults.set(true, for: Setting.welcomeShown)
        welcomeIsFirstRun = true
        showsWelcome = true
    }

    func showWelcomeAgain() {
        guard !isHistoryLockedNow() else { return }
        welcomeIsFirstRun = false
        showsWelcome = true
    }

    /// Settings closes first and then asks for the welcome, since a screen cannot present over a sheet that is leaving.
    func requestWelcomeAgain() {
        welcomeAgainRequested = true
    }

    func takeWelcomeAgainRequest() -> Bool {
        defer { welcomeAgainRequested = false }
        return welcomeAgainRequested && !isHistoryLockedNow()
    }

    func closeWelcome(startingSync: Bool = false, defaults: UserDefaults = AppDefaults.store) {
        if welcomeIsFirstRun {
            // Even when skipped on step one, mark defaults offered so reopening Welcome later never flips them on.
            defaults.set(true, for: Setting.onboardingDefaultsOffered)
            welcomeIsFirstRun = false
        }
        syncSetUpRequested = startingSync
        showsWelcome = false
    }

    /// Nothing starts sync setup while the history is locked: the request is dropped, not kept for the unlock.
    func takeSyncSetUpRequest() -> Bool {
        defer { syncSetUpRequested = false }
        return syncSetUpRequested && !isHistoryLocked
    }

    /// Turning the lock on from Welcome or Setup Review asks for fresh Face ID, Touch ID or passcode first; a refusal
    /// leaves it off, and a grant enables the lock without double-prompting or kicking the user off the current screen.
    func turnOnHistoryLock(defaults: UserDefaults = AppDefaults.store) async -> Bool {
        guard await HistoryLockPolicy.permitsSensitiveAction(
            using: historyLock.authenticator, reason: String(localized: "Turn on the history lock"),
            requireFresh: true, grace: historyLock.grace
        ) else { return false }
        defaults.set(true, for: Setting.biometricLockEnabled)
        historyLockEnabledAfterFreshAuth(defaults: defaults)
        return true
    }
}
