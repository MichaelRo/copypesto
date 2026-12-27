// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Copy, open the shelf, pick. The keys come first, because most people keep their hands on the keyboard; the double
/// click stands beside them. Without the permission there is a fourth step, the ⌘V that auto-paste would save.
struct OnboardingPracticeSteps: View {
    static func notShown(_ clip: WelcomePractice.Clip?) -> String? {
        switch clip {
        case .withoutText: String(localized: "It arrived. This field only shows text.")
        case .covered: String(localized: "It arrived. Pesto keeps it covered here.")
        case .text, nil: nil
        }
    }

    var appState: AppState
    /// What Return in the field does once the clip has landed.
    let finish: (() -> Void)?
    private let shortcut = ShelfShortcut()
    @State private var fieldHasKeyboard = false
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    private var practice: WelcomePractice {
        appState.welcomePractice
    }

    private var isGranted: Bool {
        appState.hasAccessibilityPermission
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row(1) { sampleLine }
            row(2) {
                if shortcut.label.isEmpty {
                    Text("Open the shelf from Pesto\u{2019}s menu bar icon.")
                } else {
                    ShortcutKeycaps(label: shortcut.label, spoken: shortcut.spoken)
                    Text("opens your shelf.")
                }
                Spacer(minLength: 0)
                Button("Change Shortcut\u{2026}") {
                    appState.pendingSettingsSection = SettingsSection.shortcuts.rawValue
                    appState.openSettingsFromOverlay?()
                }
                .buttonStyle(.pestoLink)
                .font(.callout)
            }
            row(3) {
                Keycap(symbol: "return").accessibilityLabel("Return")
                Text(isGranted ? "pastes the clip. So does a double-click."
                    : "copies the clip. So does a double-click.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !isGranted {
                row(4) {
                    ShortcutKeycaps(label: "⌘V", spoken: String(localized: "Command V"))
                    Text("pastes it.")
                }
            }
            field
        }
    }

    private func row(_ number: Int, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(number, format: .number)
                .font(.callout.weight(.semibold))
                .frame(minWidth: 24, minHeight: 24)
                .background(accent.opacity(0.16), in: .circle)
                .accessibilityLabel("Step \(number)")
            content()
        }
        .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var sampleLine: some View {
        HStack {
            Text(SampleCardStrip.sampleText).fontWeight(.medium)
            Spacer(minLength: 8)
            Button(practice.hasCopied ? "Copied" : "Copy") {
                appState.copyWelcomeSample(SampleCardStrip.sampleText)
            }
            .accessibilityHint("Copies the sample text")
            .accessibilityIdentifier(AccessibilityID.onboardingCopySampleButton)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .welcomeCard(radius: 12)
    }

    private var placeholder: String {
        if let notShown = Self.notShown(practice.received) { return notShown }
        return practice.hasPicked && !isGranted ? String(localized: "Copied. Now press ⌘V.")
            : String(localized: "Your clip lands here")
    }

    private var field: some View {
        @Bindable var practice = practice
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return OnboardingPracticeField(
            text: $practice.text, focusRequest: practice.focusRequest,
            onPaste: practice.paste, onFocus: { fieldHasKeyboard = $0 }, onReturn: finish
        )
        .overlay(alignment: .topLeading) {
            if practice.text.isEmpty {
                Text(placeholder)
                    .foregroundStyle(.primary.opacity(0.7))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topTrailing) {
            if practice.hasLanded {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(accent)
                    .padding(11)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(Motion.animation(.pestoPop), value: practice.hasLanded)
        .frame(height: isGranted ? 92 : 44)
        .background(Color.welcomeField(scheme), in: shape)
        .overlay(shape.strokeBorder(
            fieldHasKeyboard ? accent : .primary.opacity(contrast == .increased ? 0.8 : 0.5),
            lineWidth: fieldHasKeyboard ? 2 : 1
        ))
        .padding(.top, 4)
    }
}
