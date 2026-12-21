// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// Loads the in-memory `SimilarityIndex` and signs any unsigned clips while the iOS library is open and unlocked.
extension MobileAppState {
    func startSimilarityWork() {
        guard LaunchMode.current != .hostedTests,
              let service = storageService,
              !isSimilarityWorkPaused() else { return }
        similarityBackfill.start(service: service) { [weak self] in
            self?.isSimilarityWorkPaused() ?? true
        }
    }

    func stopSimilarityWork() {
        similarityBackfill.stop(service: storageService)
    }

    private func isSimilarityWorkPaused() -> Bool {
        isHistoryLockedNow() || ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}
