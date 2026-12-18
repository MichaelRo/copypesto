// SPDX-License-Identifier: MIT
import AuthenticationServices
import Foundation
import PestoCore

/// The one-time AutoFill tip (ADR 0012): offered in the library the first time a clip is pinned or saved as a snippet,
/// or after copying from Pesto and leaving it often (ADR 0012), never while the History Lock is on, and never again
/// once it has been shown.
extension MobileAppState {
    func clipWasKept(defaults: UserDefaults = AppDefaults.store, isLive: Bool = LaunchMode.current == .normal) {
        guard isLive || defaults.value(for: Setting.uitestShowsAutoFillTip) else { return }
        offerAutoFillTip(defaults: defaults, isLive: isLive)
    }

    func offerAutoFillTip(defaults: UserDefaults, isLive: Bool) {
        guard !offersAutoFillTip, !historyLock.isEnabled, !defaults.value(for: Setting.autoFillTipShown) else { return }
        defaults.set(true, for: Setting.autoFillTipShown)
        offersAutoFillTip = true
        if isLive, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            Task {
                let state = await ASCredentialIdentityStore.shared.state()
                if state.isEnabled { offersAutoFillTip = false }
            }
        }
    }

    func turnOnAutoFillFromTip(defaults: UserDefaults = AppDefaults.store) async {
        offersAutoFillTip = false
        defaults.set(true, for: Setting.autoFillEnabled)
        defaults.set(true, for: Setting.quickInsertEnabled)
        quickInsertSettingChanged()
        await opensAutoFillSettings()
    }

    func dismissAutoFillTip() {
        offersAutoFillTip = false
    }
}
