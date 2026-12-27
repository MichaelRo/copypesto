// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The welcome's More Options sheet: the setup subset of Review Your Setup's rows, without evidence or labels
/// (ADR 0012).
struct OnboardingMoreOptions: View {
    var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pestoSurface) private var surface

    private var options: [SetupChoice] {
        SetupReview.setupChoices(for: .mac)
            .filter { $0 != .updateChecks || appState.automaticUpdateChecks != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("More options").font(.headline).accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(options, id: \.self) { choice in
                        SetupChoiceRow(choice: choice, style: .setup, identifier: Self.identifier(for: choice))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        if choice != options.last { Divider().padding(.horizontal, 14) }
                    }
                }
                .welcomeCard()
            }
            .scrollBounceBehavior(.basedOnSize)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.pestoProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier(AccessibilityID.onboardingMoreOptionsDone)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(surface)
        .onExitCommand { dismiss() }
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
