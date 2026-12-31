// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData
import UIKit

/// What runs when Pesto comes to the front: a cold launch and each return from the background run it once, however
/// many times SwiftUI reports the scene as active.
extension MobileAppState {
    func activate(
        pasteboard: UIPasteboard = AppPasteboard.general,
        defaults: UserDefaults = AppDefaults.store,
        keyStartupCheck: ((ModelContext) -> KeyStartupDecision)? = nil
    ) async {
        if isActivated {
            await clipboardDidBecomeActive(pasteboard: pasteboard, defaults: defaults, permitsAutomaticCapture: true)
            return
        }
        HangDiagnostics.measure("boot") { boot(keyStartupCheck: keyStartupCheck) }
        if keyRecoveryState == .keychainUnavailable {
            _ = retryKeyRecovery(keyStartupCheck: keyStartupCheck, relaunchActivate: false)
        }
        guard keyRecoveryState == nil else { return }
        isActivated = true
        activationCount += 1
        lockDidBecomeActive()
        presentWelcomeOnFirstLaunch(defaults: defaults)
        reconcileKeyboardSize()
        reconcileQuickInsertPictures()
        await clipboardDidBecomeActive(pasteboard: pasteboard, defaults: defaults)
        await Task.yield()
        await syncDidBecomeActiveAsync()
        if !showsWelcome {
            inboxDidBecomeActive()
        }
        if !isBootstrapping {
            await refreshWidgetPresence()
        }
        await pruneHistory()
        startSimilarityWork()
        tellOfUnfinishedRestore()
        await noteClipsAtRisk()
    }

    /// Pesto left the foreground: whatever was shown hides again (ADR 0003), and the AutoFill set and the widget's
    /// snapshot are brought up to date before iOS may suspend the app (ADR 0022, ADR 0023).
    func didLeaveForeground() {
        isActivated = false
        if UsageEvidence.countsAsCopiedThenLeft(copiedAt: lastClipCopyAt, leftAt: clock()) {
            UsageEvidenceStore().record(.copiedThenLeft)
            noteCopiedThenLeft()
        }
        lastClipCopyAt = nil
        cancelPendingCollectionImport()
        let now = clock()
        historyLock.didLeaveForeground(at: now)
        if historyLock.locksImmediatelyOnBackground { lockHistory() }
        closeAI()
        if !historyLock.isLocked { pauseSimilarityWork() }
        secretReveal.hideAll()
        decodedJWT = nil
        let expectedExpiry = historyLock.outsideExpiresAt(at: now)
        let expiryMoved = lastQuickInsertSet != nil && lastQuickInsertSet?.expiresAt != expectedExpiry
        let needsQuickInsertFlush = !historyLock.holdsOutsideSurfaces
            && (quickInsertNeedsWrite || quickInsertRewrite != nil
                || lastQuickInsertSet == nil || quickInsertPicturesUse == nil || expiryMoved)
        let hold = backgroundWork.hold("Widget snapshot") { [weak self] in self?.quickInsertPictures?.cancel() }
        if needsQuickInsertFlush { startQuickInsertWrite() }
        Task {
            await Task.detached(priority: .utility) { LinkPreviewCache.shared.flush() }.value
            if needsQuickInsertFlush { await quickInsertSettled() }
            await refreshWidgetPresence()
            if needsQuickInsertFlush { await quickInsertPicturesSettled() }
            hold.finish()
        }
    }
}
