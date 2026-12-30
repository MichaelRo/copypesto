// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

struct SettingsSupportSection: View {
    @Environment(MobileAppState.self) private var appState

    private struct SiteLink {
        let title: LocalizedStringKey
        let symbol: String
        let url: URL?
    }

    private static let siteLinks: [SiteLink] = [
        SiteLink(title: "Website", symbol: "globe", url: URL(string: "https://copypesto.net/")),
        SiteLink(
            title: "Release Notes",
            symbol: "sparkles.rectangle.stack",
            url: URL(string: "https://copypesto.net/releases/")
        ),
        SiteLink(title: "Privacy", symbol: "hand.raised", url: URL(string: "https://copypesto.net/privacy/"))
    ]

    var body: some View {
        Section {
            FeedbackLinks()
            ForEach(Array(Self.siteLinks.enumerated()), id: \.offset) { _, link in
                if let url = link.url {
                    Link(destination: url) { Label(link.title, systemImage: link.symbol) }
                }
            }
            Button {
                MobileClipboard.write(.text(Self.diagnosticsText(appState: appState)), protected: false)
                appState.tell(String(localized: "Diagnostics copied."))
            } label: {
                Label("Copy Diagnostics", systemImage: "doc.on.clipboard")
            }
            Link(destination: CompanionApps.macDownload) {
                Label("Pesto for Mac", systemImage: "laptopcomputer")
            }
            .accessibilityIdentifier(MobileAccessibilityID.supportMacDownloadLink)
        } header: {
            SettingsSectionHeader(title: "Support", symbol: "questionmark.circle")
        } footer: {
            Text("Diagnostics include versions and switch states for a bug report. Never clips.")
        }
    }

    static func diagnosticsText(appState: MobileAppState, store: UserDefaults = AppDefaults.store) -> String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "0"
        let build = info["CFBundleVersion"] as? String ?? "0"
        let device = UIDevice.current
        let retention = store.value(for: Setting.retentionDays)
        let retentionText = retention == 0 ? "forever" : "\(retention)"
        let lines = [
            "Pesto \(version) (\(build))",
            "\(MobileOSName.current): \(device.systemVersion)",
            "Device: \(device.model)",
            "History Lock: \(store.value(for: Setting.biometricLockEnabled) ? "on" : "off")",
            "Sync: \(appState.sync?.isEnabled == true ? "on" : "off")",
            "Link Previews: \(store.value(for: Setting.linkPreviews) ? "on" : "off")",
            "Widgets: \(store.value(for: Setting.widgetsEnabled) ? "on" : "off")",
            "Add copies on open: \(store.value(for: Setting.addsCopiesOnOpen) ? "on" : "off")",
            "Keeps clips for (days): \(retentionText)"
        ]
        return lines.joined(separator: "\n")
    }
}

struct SettingsSetupSection: View {
    let close: () -> Void
    @Environment(MobileAppState.self) private var appState

    var body: some View {
        Section {
            NavigationLink("Review Your Setup\u{2026}", value: LibraryModel.SettingsDestination.setupReview)
                .accessibilityIdentifier(MobileAccessibilityID.setupReviewButton)
            Button("Show Welcome Screen") {
                appState.requestWelcomeAgain()
                close()
            }
            .accessibilityIdentifier(MobileAccessibilityID.showWelcomeAgain)
        } footer: {
            Text(AppVersion.displayString())
        }
    }
}
