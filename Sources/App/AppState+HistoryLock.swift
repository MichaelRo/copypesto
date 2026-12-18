// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

@MainActor
extension AppState {
    /// Unlocks only if the user authenticates; with nothing able to authenticate, history stays locked.
    func performBiometricUnlock() async {
        let unlocked = await withSystemAuthenticationDialog {
            await HistoryLockPolicy.unlock(using: UserAuthenticator.current)
        }
        guard unlocked else { return }
        completeUnlock()
    }

    func completeUnlock(at date: Date = Date()) {
        AuthenticationGrace.shared.record()
        let wasLocked = isHistoryLocked
        suppressAutomaticUnlockPrompt = false
        isHistoryLocked = false
        lastBiometricUnlock = date
        historyStore?.setVisible(isOverlayVisible || isPinnedWindowVisible)
        if wasLocked { startSimilarityWork() }
    }

    /// Immediately locks history and purges decrypted previews from memory.
    func lockHistory() {
        guard AppDefaults.store.value(for: Setting.biometricLockEnabled) else { return }
        cancelAsk()
        lastBiometricUnlock = nil
        suppressAutomaticUnlockPrompt = true
        isHistoryLocked = true
        openedLockedCollections = []
        revealedCoverIDs = []
        revealedSecretIDs = []
        closeTextEditor?()
        closeNewClip?()
        clipboardBeforeLastItemWrite = ""
        aiResult = nil
        storageService?.undoHistory.clear()
        syncController?.endPairingCode()
        stopSimilarityWork()
        dismissUndoOffer()
        suppressShelfSuggestions()
        purgeLockedHistoryCaches()
    }

    /// Clears all decrypted previews, search text, thumbnails, link caches, and grace state while locked.
    func purgeLockedHistoryCaches() {
        historyStore?.setVisible(false)
        PreviewTextCache.shared.clear()
        historyStore?.dropSearchText()
        ThumbnailService.clearAll()
        LinkPreviewCache.shared.clear()
        BarcodeDetector.clearCache()
        AuthenticationGrace.shared.clear()
        QuickLookPreviewController.sweepStaleTempFiles()
    }
}
