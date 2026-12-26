// SPDX-License-Identifier: MIT
import SwiftUI

extension Binding {
    /// For a setting that deletes clips: a history whose lock is due is unlocked before the new value is written, and
    /// a refused unlock writes nothing (ADR 0003).
    @MainActor
    func afterUnlock(_ appState: AppState) -> Binding<Value> where Value: Sendable {
        Binding(
            get: { wrappedValue },
            set: { value in
                guard appState.refusesHistoryChanges else {
                    wrappedValue = value
                    return
                }
                Task {
                    if await appState.unlockHistoryIfNeeded() { wrappedValue = value }
                }
            }
        )
    }
}
