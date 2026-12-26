// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// What the Keychain page says, as a card, so the welcome can say it in place of its own.
struct KeychainCard: View {
    let stage: KeyApproval.Stage
    var questions = 1
    let goOn: () -> Void
    /// nil in the welcome, which can be closed.
    var quit: (() -> Void)?

    @Environment(\.pestoAccent) private var accent
    @AccessibilityFocusState private var headingFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(words.title)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($headingFocused)
            ForEach(words.lines, id: \.self) { line in
                Text(line)
                    .lineSpacing(1.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            buttons.padding(.top, 18)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .welcomeCallout(accent)
        .onAppear { headingFocused = true }
        .onChange(of: stage) {
            guard headingFocused || stage == .asking || stage == .unlocking else { return headingFocused = true }
            Announcer.announce(words.title, priority: .high)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        if words.button.isEmpty {
            HStack(spacing: 9) {
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text("Waiting for macOS\u{2026}").pestoQuiet()
            }
            .frame(minHeight: 32)
        } else {
            HStack(spacing: 10) {
                if let quit, stage != .openForNow {
                    Button(action: quit) { Text("Quit Pesto").frame(minWidth: 80) }
                        .buttonStyle(WelcomeQuietButtonStyle())
                        .accessibilityIdentifier(AccessibilityID.keychainQuitButton)
                }
                Button(action: goOn) { Text(words.button).frame(maxWidth: .infinity) }
                    .buttonStyle(.pestoProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier(AccessibilityID.keychainContinueButton)
            }
        }
    }

    private var words: KeychainPageWords {
        KeychainPageWords(stage: stage, questions: questions)
    }
}
