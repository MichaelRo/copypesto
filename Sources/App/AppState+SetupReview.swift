// SPDX-License-Identifier: MIT
import PestoCore

extension AppState {
    /// The facts Review Your Setup is computed from, read once when the sheet opens. Counts only; no clip.
    func setupReview() async -> SetupReview {
        let defaults = AppDefaults.store
        let backup = AutoBackupSettings()
        var facts = SetupFacts()
        facts.accessibilityTrusted = AccessibilityAccess.isTrusted
        facts.pasteAccessNeedsAttention = PasteboardCaptureAccess.current().needsAttention
        facts.launchesAtLogin = LoginItemService().status == .enabled
        facts.checksForUpdates = automaticUpdateChecks?.get() ?? true
        facts.linkPreviews = defaults.value(for: Setting.linkPreviews)
        facts.keepsRemoteCopies = defaults.value(for: Setting.keepsRemoteCopies)
        facts.backupIsSetUp = backup.isEnabled
        facts.backupProblem = backup.isEnabled && backup.problem != nil
        facts.contentIsHidden = isHistoryLockedNow()
            || isContentCovered(screenSharingPrivacy: defaults.value(for: Setting.screenSharingPrivacy))
        if !facts.contentIsHidden, let counts = try? await storageService?.setupReviewCounts() {
            facts.pinnedAndSnippets = counts.pinned
            facts.linksCopied = counts.linksCopied
        }
        return SetupReview(platform: .mac, facts: facts, evidence: UsageEvidenceStore().evidence)
    }

    /// Rows left as they were in Worth a look are marked seen, so they never return to the top.
    func closeSetupReview(_ review: SetupReview, resolved: Set<SetupChoice>) {
        let store = UsageEvidenceStore()
        for choice in review.choicesToMarkSeen(resolved: resolved) {
            store.markSeen(choice.rawValue)
        }
    }
}
