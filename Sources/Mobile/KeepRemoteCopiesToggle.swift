// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// As on the Mac: a copy that came from another device by Universal Clipboard is kept only when the person asks, by
/// the app and the keyboard alike (ADR 0104), so a change rewrites the set the keyboard reads it from.
struct KeepRemoteCopiesToggle: View {
    @Environment(MobileAppState.self) private var appState
    @AppStorage(Setting.keepsRemoteCopies) private var keepsRemoteCopies: Bool

    var body: some View {
        Toggle("Keep copies from other devices", isOn: $keepsRemoteCopies)
            .onChange(of: keepsRemoteCopies) { appState.writeQuickInsert() }
    }
}
