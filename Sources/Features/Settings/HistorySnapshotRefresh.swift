// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

private struct HistorySnapshotRefresh: ViewModifier {
    @Environment(AppState.self) private var appState: AppState
    @Environment(\.modelContext) private var modelContext
    @Binding var snapshot: PrivacySnapshot?
    @State private var saves = 0
    @State private var observer: (any NSObjectProtocol)?

    func body(content: Content) -> some View {
        content
            .task(id: saves) {
                if snapshot != nil {
                    try? await Task.sleep(for: .seconds(1))
                }
                guard !Task.isCancelled else { return }
                snapshot = await appState.privacySnapshot?()
            }
            .onAppear {
                guard observer == nil else { return }
                observer = ModelSaveObserver.observeChanges(in: modelContext.container) { _ in saves += 1 }
            }
            .onDisappear {
                if let observer { NotificationCenter.default.removeObserver(observer) }
                observer = nil
            }
    }
}

extension View {
    /// Fills `snapshot` at once and keeps it current, a second after the last of a burst of saves.
    func followsHistory(_ snapshot: Binding<PrivacySnapshot?>) -> some View {
        modifier(HistorySnapshotRefresh(snapshot: snapshot))
    }
}
