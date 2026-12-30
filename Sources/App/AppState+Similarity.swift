// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

@MainActor
extension AppState {
    /// Loads the signatures of clips that look alike into memory, then signs clips that have none, a few at a time,
    /// while the Mac is idle. It stops while the history is locked or Low Power Mode is on (ADR 0016).
    func startSimilarityWork(forceReload: Bool = false) {
        guard LaunchMode.current.usesSystemIntegrations, let service = storageService else { return }
        similarityBackfill.start(service: service, forceReload: forceReload) { [weak self] in
            self?.isSimilarityWorkPaused() ?? true
        }
    }

    /// The history locked or was wiped: nothing derived from clips stays in memory.
    func stopSimilarityWork() {
        similarityBackfill.stop(service: storageService)
    }

    private func isSimilarityWorkPaused() -> Bool {
        isHistoryLocked || ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}
