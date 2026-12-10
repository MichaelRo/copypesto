// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct ClipExpiryMenu: View {
    let item: ClipboardItem

    var body: some View {
        Menu("Set Expiry", systemImage: "clock") { ClipExpiryMenuItems(item: item) }
    }
}

/// The expiry choices, shared by the card menu's Set Expiry and the detail's expiry chip.
struct ClipExpiryMenuItems: View {
    let item: ClipboardItem
    @Environment(MobileAppState.self) private var appState

    var body: some View {
        Button("Expire in 1 Hour") { appState.setTimedExpiry(of: item, after: 3600) }
        Button("Expire in 24 Hours") { appState.setTimedExpiry(of: item, after: 86_400) }
        Button("Expire in 1 Week") { appState.setTimedExpiry(of: item, after: 7 * 86_400) }
        if item.expiresAt != nil {
            Button("Clear Expiry", role: .destructive) { appState.setTimedExpiry(of: item, after: nil) }
        }
    }
}
