// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import UIKit

/// What runs when Pesto comes to the front: a cold launch and each return from the background run it once, however
/// many times SwiftUI reports the scene as active.
extension MobileAppState {
    func activate(pasteboard: UIPasteboard = AppPasteboard.general, defaults: UserDefaults = AppDefaults.store) async {
        if isActivated {
            await clipboardDidBecomeActive(pasteboard: pasteboard, defaults: defaults, permitsAutomaticCapture: true)
            return
        }
        HangDiagnostics.measure("boot") { boot() }
        guard keyRecoveryState == nil else { return }
        isActivated = true
        activationCount += 1
        lockDidBecomeActive()
        reconcileKeyboardSize()
        await clipboardDidBecomeActive(pasteboard: pasteboard, defaults: defaults)
        await Task.yield()
        await syncDidBecomeActiveAsync()
        inboxDidBecomeActive()
        await refreshWidgetPresence()
        await pruneHistory()
        startSimilarityWork()
    }
}
