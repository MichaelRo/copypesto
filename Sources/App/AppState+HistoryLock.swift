// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import PestoCoreNetworking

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
        draggingItemID = nil
        isDragging = false
        draggingPinboardID = nil
        isCreatingCollection = false
        cancelHardSecretConfirmation()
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

    /// Whether the lock's interval has passed, without applying it: a save the person did not ask for (focus moving
    /// on, the window losing key) waits rather than raising Touch ID (ADR 0016).
    var historyLockIsDue: Bool {
        HistoryLockPolicy.isLocked(
            enabled: AppDefaults.store.value(for: Setting.biometricLockEnabled),
            timeoutMinutes: AuthenticationGrace.minutes(),
            lastUnlock: HistoryLockPolicy.effectiveLastUnlock(
                lastBiometricUnlock,
                switchedOnAt: AppDefaults.store.value(for: Setting.historyLockSwitchedOnAt)
            ),
            now: .now
        )
    }

    /// Locks the history if the lock is enabled and the idle timeout has elapsed.
    /// Call when the overlay or floating window is shown.
    func checkAndApplyBiometricLock(closesTextEditor: Bool = true) {
        isHistoryLocked = historyLockIsDue
        // Decrypted previews must not outlive the lock, and neither may what could be undone.
        if isHistoryLocked {
            cancelAsk()
            openedLockedCollections = []
            revealedCoverIDs = []
            revealedSecretIDs = []
            draggingItemID = nil
            isDragging = false
            draggingPinboardID = nil
            isCreatingCollection = false
            cancelHardSecretConfirmation()
            if closesTextEditor { closeTextEditor?() }
            clipboardBeforeLastItemWrite = ""
            storageService?.undoHistory.clear()
            stopSimilarityWork()
            dismissUndoOffer()
            suppressShelfSuggestions()
            purgeLockedHistoryCaches()
        }
    }

    /// Refreshes the lock and reports it. Every entry point that reveals or pastes history asks this first.
    func isHistoryLockedNow() -> Bool {
        checkAndApplyBiometricLock()
        return isHistoryLocked
    }

    /// Locks an unlocked history whose idle timeout has passed. Surfaces that stay on screen (floating window,
    /// Settings) never ask on their own, so a timer calls this.
    func relockIfIdle() {
        guard !isHistoryLocked, AppDefaults.store.value(for: Setting.biometricLockEnabled) else { return }
        checkAndApplyBiometricLock()
    }

    func startLockWatchdog() {
        guard lockWatchdog == nil, LaunchMode.current.usesSystemIntegrations else { return }
        lockWatchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                await self?.refreshAuthenticationAvailability()
                self?.relockIfIdle()
            }
        }
    }

    /// Clears all decrypted previews, search text, thumbnails, link caches, barcode results, and grace state while
    /// locked.
    func purgeLockedHistoryCaches() {
        historyStore?.setVisible(false)
        historyStore?.dropSearchText()
        LockCachePurge.clearAll()
        URLMetadataFetcher.shared.purgeMemoryCache()
        QuickLookPreviewController.sweepStaleTempFiles()
    }
}
