// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct SettingsSupportSection: View {
    var body: some View {
        Section {
            FeedbackLinks()
            Link(destination: CompanionApps.macDownload) {
                Label("Pesto for Mac", systemImage: "laptopcomputer")
            }
            .accessibilityIdentifier(MobileAccessibilityID.supportMacDownloadLink)
        } header: {
            SettingsSectionHeader(title: "Support", symbol: "questionmark.circle")
        }
    }
}

struct SettingsSetupSection: View {
    let close: () -> Void
    @Environment(MobileAppState.self) private var appState

    var body: some View {
        Section {
            NavigationLink("Review Your Setup\u{2026}", value: LibraryModel.SettingsDestination.setupReview)
                .accessibilityIdentifier(MobileAccessibilityID.setupReviewButton)
            Button("Show Welcome Again") {
                appState.requestWelcomeAgain()
                close()
            }
            .accessibilityIdentifier(MobileAccessibilityID.showWelcomeAgain)
        } footer: {
            Text(AppVersion.displayString())
        }
    }
}
