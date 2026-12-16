// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The first row of General: the way back to setup's choices, and to what is worth a look (ADR 0125).
struct SetupReviewEntry: View {
    @Environment(AppState.self) private var appState: AppState
    @State private var review: SetupReview?

    var body: some View {
        Section {
            LabeledContent {
                Button("Review\u{2026}") {
                    Task { review = await appState.setupReview() }
                }
                .accessibilityIdentifier(AccessibilityID.setupReviewButton)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Review Your Setup")
                    Text("The choices from setup, and anything worth a look.").pestoCaption()
                }
            }
            .settingsRow("Review Your Setup")
        }
        .sheet(isPresented: Binding(get: { review != nil }, set: { if !$0 { review = nil } })) {
            if let review {
                SetupReviewSheet(
                    review: review,
                    openInSettings: { section, row in
                        close(review, resolved: [])
                        appState.pendingSettingsRow = row
                        appState.pendingSettingsSection = section.rawValue
                    },
                    close: { close(review, resolved: $0) }
                )
                .environment(appState)
            }
        }
    }

    private func close(_ shown: SetupReview, resolved: Set<SetupChoice>) {
        appState.closeSetupReview(shown, resolved: resolved)
        review = nil
    }
}
