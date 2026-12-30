// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// Loads the in-memory `SimilarityIndex` and signs any unsigned clips while the iOS library is open and unlocked.
extension MobileAppState {
    func startSimilarityWork(forceReload: Bool = false) {
        guard LaunchMode.current != .hostedTests,
              let service = storageService,
              !isSimilarityWorkPaused() else { return }
        similarityBackfill.start(service: service, forceReload: forceReload) { [weak self] in
            self?.isSimilarityWorkPaused() ?? true
        }
    }

    /// Pauses background signing without discarding the warm in-memory index across normal background/foreground
    /// switches (I3). History Lock, Clear History, and memory warnings still call `stopSimilarityWork()`.
    func pauseSimilarityWork() {
        similarityBackfill.pause()
    }

    func stopSimilarityWork() {
        similarityBackfill.stop(service: storageService)
    }

    private func isSimilarityWorkPaused() -> Bool {
        isHistoryLockedNow() || ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}
