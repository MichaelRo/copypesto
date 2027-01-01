// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import PestoCoreNetworking

/// What the History Lock does to the app (ADR 0020), as the Mac's `AppState.lockHistory` does: nothing decrypted
/// stays in memory, Undo forgets, Shortcuts find nothing, sync pauses, and what was shared or tapped on a widget
/// waits for the unlock. With the lock on and `showsClipsOutsideWhileLocked` off, outside surfaces lock with the
/// app and expire after the grace window.
extension MobileAppState {
    var isHistoryLocked: Bool {
        historyLock.isLocked
    }

    /// Asks the lock first, so a Shortcut run while Pesto is away past the timeout finds it locked.
    func isHistoryLockedNow() -> Bool {
        if historyLock.lockIfAwayTooLong(at: clock()) { forgetUnlockedState() }
        return historyLock.isLocked
    }

    func lockDidBecomeActive() {
        _ = isHistoryLockedNow()
        historyLock.didBecomeActive()
    }

    func deviceDidLock() {
        historyLock.deviceDidLock()
        secretReveal.hideAll()
        decodedJWT = nil
        pendingHardSecretOverrideID = nil
        if historyLock.isLocked {
            forgetUnlockedState()
        }
    }

    func lockHistory() {
        guard historyLock.isEnabled else { return }
        historyLock.lock()
        forgetUnlockedState()
    }

    @discardableResult
    func unlockHistory() async -> Bool {
        guard await historyLock.unlock() else { return false }
        didUnlock()
        return true
    }

    /// Where nothing can authenticate the lock protects no one, so the lock screen offers to turn it off (the Mac's
    /// `HistoryLockPolicy.permitsTurningLockOff`).
    func turnOffHistoryLock() async -> Bool {
        guard await HistoryLockPolicy.permitsTurningLockOff(
            using: historyLock.authenticator, reason: String(localized: "Turn off the history lock"),
            grace: historyLock.grace
        ) else { return false }
        AppDefaults.store.set(false, for: Setting.biometricLockEnabled)
        historyLockSettingChanged()
        return true
    }

    /// Turning the lock on after a fresh Face ID / Touch ID / passcode prompt already verified the person right now,
    /// so keep the current screen open while engaging the lock policy for the next background / device-lock transition.
    func historyLockEnabledAfterFreshAuth(defaults: UserDefaults = AppDefaults.store) {
        guard historyLock.isEnabled else { return }
        HistoryLockPolicy.lockWasSwitchedOn(defaults: defaults)
        offersAutoFillTip = false
        addCopiesTipCount = nil
        if !isActivated, historyLock.locksImmediatelyOnBackground {
            lockHistory()
        } else {
            writeOutsideSurfaces()
        }
    }

    func historyLockSettingChanged() {
        if historyLock.isEnabled {
            HistoryLockPolicy.lockWasSwitchedOn()
            offersAutoFillTip = false
            addCopiesTipCount = nil
            historyLock.lock()
            forgetUnlockedState()
        } else {
            let wasLocked = historyLock.isLocked
            historyLock.lockWasTurnedOff()
            if wasLocked { didUnlock() } else { writeOutsideSurfaces() }
        }
    }

    private func forgetUnlockedState() {
        showsWelcome = false
        welcomeIsFirstRun = false
        welcomeAgainRequested = false
        syncSetUpRequested = false
        ShareFile.removeAll()
        Self.clearImportStaging()
        secretReveal.hideAll()
        decodedJWT = nil
        pendingHardSecretOverrideID = nil
        closeAI()
        storageService?.undoHistory.clear()
        sync?.historyDidLock()
        undoOfferDismissal?.cancel()
        undoOffer = nil
        undoOfferNote = nil
        clipboardOfferCount = nil
        hasSupportedPasteboardContent = false
        pendingFill = nil
        cancelPendingCollectionImport()
        cancelPendingTextArrivals()
        linkedClip = nil
        shortcutSearchQuery = nil
        historyStore?.setVisible(false)
        historyStore?.dropSearchText()
        stopSimilarityWork()
        CardMedia.clearAnimationCache()
        quickInsertTextCache.removeAll()
        ItemFootLineView.clearIconCache()
        LockCachePurge.clearAll(clearGrace: false)
        URLMetadataFetcher.shared.purgeMemoryCache()
        removeShareCollections()
        emptyOutsideSurfaces()
    }

    private func didUnlock() {
        historyStore?.setVisible(true)
        syncDidBecomeActive()
        inboxDidBecomeActive()
        reconcileKeyboardSize()
        writeShareCollections()
        writeOutsideSurfaces()
        startSimilarityWork()
        Task {
            await clipboardDidBecomeActive()
            tellOfUnfinishedRestore()
            await noteClipsAtRisk()
        }
        if let link = heldLink {
            heldLink = nil
            let priorScoped = heldSecurityScopedURL
            heldSecurityScopedURL = nil
            open(link)
            priorScoped?.stopAccessingSecurityScopedResource()
        }
    }

    /// The toggle under the lock row: with it on the widget and the set are written as without the lock, with it off
    /// they go back to saying Locked and holding nothing.
    func showsClipsOutsideSettingChanged() {
        guard historyLock.isEnabled else { return }
        if historyLock.holdsOutsideSurfaces { emptyOutsideSurfaces() } else { writeOutsideSurfaces() }
    }

    private func emptyOutsideSurfaces() {
        guard historyLock.holdsOutsideSurfaces else { return }
        emptyQuickInsert()
        performWidgetEmpty()
    }

    private func writeOutsideSurfaces() {
        writeQuickInsert()
        Task { await refreshWidgetPresence() }
    }
}
