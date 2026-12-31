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

    /// Asks for the unlock when the history is locked, keeping an open editor's draft. True when it is open afterwards.
    func unlockHistoryIfNeeded() async -> Bool {
        checkAndApplyBiometricLock(closesTextEditor: false)
        if isHistoryLocked { await performBiometricUnlock() }
        return !isHistoryLocked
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

    /// A Touch ID given for one action starts the unlocked time again, or the lock would take down what it opened.
    func noteFreshAuthentication() {
        guard AppDefaults.store.value(for: Setting.biometricLockEnabled) else { return }
        completeUnlock()
    }

    /// For a button on a sheet that closes when the history locks: a lock that is due asks here instead of closing the
    /// sheet under the question, and one that engaged meanwhile refuses.
    func permitsFromOpenSheet(reason: String) async -> Bool {
        guard refusesHistoryChanges else { return true }
        guard await ProtectedAction.permitted(reason: reason, requireFresh: true), !isHistoryLocked else {
            return false
        }
        noteFreshAuthentication()
        return true
    }

    /// Immediately locks history and purges decrypted previews from memory.
    func lockHistory() {
        guard AppDefaults.store.value(for: Setting.biometricLockEnabled) else { return }
        lastBiometricUnlock = nil
        suppressAutomaticUnlockPrompt = true
        isHistoryLocked = true
        forgetUnlockedState(closesTextEditor: true, closesNewClip: true)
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

    /// Whether a change to the history must be refused, asked without applying the lock.
    var refusesHistoryChanges: Bool {
        isHistoryLocked || historyLockIsDue
    }

    /// The service for a change or a read the person asks for: nil while the history is locked, so nothing happens.
    /// Capture and expiry go on behind the lock with `storageService`.
    var unlockedStorage: StorageService? {
        isHistoryLockedNow() ? nil : storageService
    }

    /// Locks the history if the lock is enabled and the idle timeout has elapsed.
    /// Call when the overlay or floating window is shown.
    func checkAndApplyBiometricLock(closesTextEditor: Bool = true) {
        let wasLocked = isHistoryLocked
        // Once locked, only an unlock or switching the lock off opens it: a longer timeout chosen meanwhile must not.
        let staysLocked = wasLocked && AppDefaults.store.value(for: Setting.biometricLockEnabled)
        let nextLocked = staysLocked || historyLockIsDue
        if isHistoryLocked != nextLocked {
            isHistoryLocked = nextLocked
        }
        // Decrypted previews must not outlive the lock, and neither may what could be undone. Avoid mutating
        // `@Observable` search/UI flags when already locked so SwiftUI reads during `body` never loop.
        if nextLocked {
            if !wasLocked {
                forgetUnlockedState(closesTextEditor: closesTextEditor, closesNewClip: false)
            } else {
                if closesTextEditor, isTextEditorOpen { closeTextEditor?() }
                purgeLockedHistoryCaches()
            }
        }
    }

    /// Single cleanup routine shared by explicit lock and idle timeout so neither can drift.
    private func forgetUnlockedState(closesTextEditor: Bool, closesNewClip: Bool) {
        deactivateSearch(clearingText: true)
        cancelAIWork()
        cancelActiveStack?()
        cancelFillInPrompt?()
        openedLockedCollections = []
        revealedCoverIDs = []
        revealedSecretIDs = []
        draggingItemID = nil
        isDragging = false
        draggingPinboardID = nil
        isCreatingCollection = false
        cancelHardSecretConfirmation()
        if closesTextEditor { closeTextEditor?() }
        if closesNewClip { closeNewClip?() }
        clipboardBeforeLastItemWrite = ""
        pendingImageCompanion = nil
        welcomePractice.startOver()
        aiResult = nil
        aiIsLoading = false
        aiRun = nil
        libraryImport.stopForLock()
        storageService?.undoHistory.clear()
        syncController?.historyDidLock()
        stopSimilarityWork()
        dismissUndoOffer()
        dismissExcludedCopyNotice()
        suppressShelfSuggestions()
        purgeLockedHistoryCaches()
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

    /// Clears all decrypted previews, search text, undo history, thumbnails, link caches, barcode results, and grace
    /// state while locked.
    func purgeLockedHistoryCaches() {
        storageService?.undoHistory.clear()
        historyStore?.setVisible(false)
        historyStore?.dropSearchText()
        LockCachePurge.clearAll()
        ColorStringDetector.clearCache()
        MetaRowPlanner.clearCache()
        AnimatedGIFClock.shared.clearFrames()
        URLMetadataFetcher.shared.purgeMemoryCache()
        QuickLookPreviewController.sweepStaleTempFiles()
    }

    /// Observation notifies on every assignment, equal value or not, and this runs on a timer while the shelf is
    /// open: only a change may be assigned.
    func recheckAccessibility() {
        let trusted = AccessibilityAccess.isTrusted
        guard trusted != hasAccessibilityPermission else { return }
        hasAccessibilityPermission = trusted
        if trusted { AppDefaults.store.set(true, for: Setting.hadAccessibility) }
    }

    /// Refreshes biometric availability off the main thread (`canAuthenticate()` is synchronous, ~15 ms).
    func refreshAuthenticationAvailability(
        using authenticator: any UserAuthenticating = UserAuthenticator.current
    ) async {
        let current = await Task.detached(priority: .utility) { authenticator.availability }.value
        if current != authenticationAvailability { authenticationAvailability = current }
    }
}
