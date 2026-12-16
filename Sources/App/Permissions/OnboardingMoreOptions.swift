// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Setup's More options: the setup subset of Review Your Setup's rows, without evidence or labels (ADR 0057, 0125).
struct OnboardingMoreOptions: View {
    var appState: AppState

    var body: some View {
        ForEach(SetupReview.setupChoices(for: .mac), id: \.self) { choice in
            SetupChoiceRow(choice: choice, style: .compact, identifier: Self.identifier(for: choice))
        }
        .environment(appState)
    }

    private static func identifier(for choice: SetupChoice) -> String? {
        switch choice {
        case .remoteCopies: AccessibilityID.onboardingDevicesToggle
        case .linkPreviews: AccessibilityID.onboardingLinkPreviewsToggle
        case .retention: AccessibilityID.onboardingRetentionPicker
        case .updateChecks: AccessibilityID.onboardingUpdatesToggle
        default: nil
        }
    }
}
