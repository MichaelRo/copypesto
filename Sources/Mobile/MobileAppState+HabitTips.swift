// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// The library tips that come from the person's own numbers (ADR 0125, `MobileHabitTips`): Add copies when Pesto
/// opens after adding copies with the Paste button, and the AutoFill tip after copying from Pesto and leaving it.
/// Each is shown once ever and never while the History Lock is on.
extension MobileAppState {
    /// Review Your Setup shows no evidence while the history is locked or its contents are covered (ADR 0125).
    var hidesSetupEvidence: Bool {
        historyLock.isLocked || secretReveal.isContentCovered
    }

    func noteCopyAddedByHand(
        defaults: UserDefaults = AppDefaults.store, isLive: Bool = LaunchMode.current == .normal
    ) {
        guard isLive, addCopiesTipCount == nil, !offersAutoFillTip else { return }
        guard let count = MobileHabitTips.addCopiesOnOpen(
            evidence: UsageEvidenceStore(defaults: defaults).evidence,
            addsCopiesOnOpen: defaults.value(for: Setting.addsCopiesOnOpen),
            alreadyShown: defaults.value(for: Setting.addCopiesTipShown),
            isLocked: historyLock.isEnabled,
            now: clock()
        ) else { return }
        defaults.set(true, for: Setting.addCopiesTipShown)
        addCopiesTipCount = count
    }

    func turnOnAddCopiesFromTip(defaults: UserDefaults = AppDefaults.store) {
        addCopiesTipCount = nil
        defaults.set(true, for: Setting.addsCopiesOnOpen)
        tell(String(localized: "Pesto adds new copies when it opens."))
    }

    func dismissAddCopiesTip() {
        addCopiesTipCount = nil
    }

    func noteCopiedThenLeft(defaults: UserDefaults = AppDefaults.store, isLive: Bool = LaunchMode.current == .normal) {
        guard isLive, addCopiesTipCount == nil else { return }
        guard MobileHabitTips.offersAutoFillTip(
            evidence: UsageEvidenceStore(defaults: defaults).evidence,
            alreadyShown: defaults.value(for: Setting.autoFillTipShown),
            insertTurnedOff: !defaults.value(for: Setting.quickInsertEnabled),
            isLocked: historyLock.isEnabled,
            now: clock()
        ) else { return }
        offerAutoFillTip(defaults: defaults, isLive: isLive)
    }
}
