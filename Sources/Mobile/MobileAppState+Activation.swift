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
        reconcileKeyboardSize()
        reconcileQuickInsertPictures()
        await clipboardDidBecomeActive(pasteboard: pasteboard, defaults: defaults)
        await Task.yield()
        await syncDidBecomeActiveAsync()
        inboxDidBecomeActive()
        if !isBootstrapping {
            await refreshWidgetPresence()
        }
        await pruneHistory()
        startSimilarityWork()
    }
}
