// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Settings shows clip text, titles and app names in a few places (Most pasted, Snippets, pinned shortcuts,
/// collections).
/// While the History Lock is on and the history is locked, those places show an unlock prompt instead. The ones that
/// show the clips themselves are also covered while clip contents are hidden (ADR 0003).
struct HistoryLockGate<Content: View>: View {
    @Environment(AppState.self) private var appState: AppState
    @AppStorage(Setting.screenSharingPrivacy) private var screenSharingPrivacy: Bool
    var showsClips = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        Group {
            if appState.isHistoryLocked {
                VStack(alignment: .leading, spacing: 8) {
                    Label("History is locked", systemImage: "lock.fill")
                    Text("Unlock to see your clips here.").pestoCaption()
                    Button("Unlock") { Task { await appState.performBiometricUnlock() } }
                }
            } else if showsClips, appState.isContentCovered(screenSharingPrivacy: screenSharingPrivacy) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Clip contents are hidden", systemImage: "eye.slash")
                    Text("You hid them, or your screen may be shared.").pestoCaption()
                    Button("Show Clip Contents") { appState.showClipContents() }
                }
                .accessibilityIdentifier(AccessibilityID.settingsContentCover)
            } else {
                content()
            }
        }
        .onAppear { appState.checkAndApplyBiometricLock() }
    }
}
