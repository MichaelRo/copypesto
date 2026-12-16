// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Sync and Universal Clipboard side by side, because both bring clips from other devices: sync from the person's
/// own Pesto devices, Universal Clipboard from any Apple device on their Apple Account, which sync does not reach (a
/// work Mac). The footer says what the toggle adds in each case; a copy that arrives both ways is one clip.
struct OtherDevicesSection: View {
    @Environment(MobileAppState.self) private var appState
    @AppStorage(Setting.syncEnabled) private var syncEnabled: Bool

    static func footer(syncEnabled: Bool) -> String {
        syncEnabled
            ? String(localized: """
            Clips from your synced devices arrive through sync either way, and the same copy arriving both ways is \
            one clip. This also keeps copies from your other Apple devices, like a work Mac.
            """)
            : String(localized: """
            What you copy on your Mac or iPad appears here through Universal Clipboard. Off, Pesto keeps only what \
            you copy on this device.
            """)
    }

    struct SyncRowSummary: Equatable {
        let title: String
        let tone: MobileSyncStatus.Tone?
    }

    static func syncRowSummary(status: MobileSyncStatus?, syncEnabled: Bool) -> SyncRowSummary {
        if let status {
            return SyncRowSummary(title: status.title, tone: status.tone)
        }
        return SyncRowSummary(title: syncEnabled ? String(localized: "On") : String(localized: "Off"), tone: nil)
    }

    var body: some View {
        let summary = Self.syncRowSummary(status: appState.sync?.status, syncEnabled: syncEnabled)
        Section {
            NavigationLink {
                SyncSettingsView()
            } label: {
                LabeledContent("Sync") {
                    HStack(spacing: 6) {
                        if let tone = summary.tone {
                            Circle()
                                .fill(Self.dotColor(for: tone))
                                .frame(width: 8, height: 8)
                        }
                        Text(summary.title)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityIdentifier(MobileAccessibilityID.syncSettingsLink)
            KeepRemoteCopiesToggle()
        } header: {
            SettingsSectionHeader(title: "Other Devices", symbol: "laptopcomputer.and.iphone")
        } footer: {
            Text(Self.footer(syncEnabled: syncEnabled))
        }
    }

    private static func dotColor(for tone: MobileSyncStatus.Tone) -> Color {
        switch tone {
        case .good: .green
        case .neutral: .secondary
        case .attention: .orange
        case .problem: .red
        }
    }
}
