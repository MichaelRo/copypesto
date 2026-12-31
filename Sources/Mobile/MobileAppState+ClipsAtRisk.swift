// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// The one-time reminder to turn on Sync or save a backup (ADR 0012, `MobileHabitTips.clipsAtRisk`). It counts as shown
/// only once it was on screen, because another banner may take its place.
extension MobileAppState {
    func noteClipsAtRisk(isLive: Bool = LaunchMode.current == .normal) async {
        let isForced = defaults.value(for: Setting.uitestShowsClipsAtRisk)
        guard isLive || isForced else { return }
        await launchWork?.value
        guard clipsAtRiskCount == nil, !showsWelcome, !offersAutoFillTip, addCopiesTipCount == nil,
              !hidesSetupEvidence, storeIsOnDisk,
              !defaults.value(for: Setting.clipsAtRiskShown), !defaults.value(for: Setting.syncEnabled),
              let count = try? await storageService?.clipCount(), !hidesSetupEvidence else { return }
        clipsAtRiskCount = MobileHabitTips.clipsAtRisk(
            clips: count, syncIsOn: defaults.value(for: Setting.syncEnabled),
            lastBackup: Self.lastKnownBackup(in: defaults),
            alreadyShown: defaults.value(for: Setting.clipsAtRiskShown), now: clock(),
            minimumClips: isForced ? 1 : MobileHabitTips.clipsAtRiskCount
        )
    }

    func clipsAtRiskWasShown() {
        defaults.set(true, for: Setting.clipsAtRiskShown)
    }

    func dismissClipsAtRisk() {
        clipsAtRiskCount = nil
    }

    /// The newest backup this device saved or was restored from: on a new iPhone filled from a backup, that file still
    /// holds its clips.
    static func lastKnownBackup(in defaults: UserDefaults) -> Date? {
        let newest = max(
            defaults.value(for: Setting.lastManualBackup), defaults.value(for: Setting.lastRestoredBackup)
        )
        return newest > .distantPast ? newest : nil
    }
}
