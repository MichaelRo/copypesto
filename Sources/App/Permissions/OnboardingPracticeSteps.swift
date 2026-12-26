// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Copy, open the shelf, pick. The keys come first, because most people keep their hands on the keyboard; the double
/// click stands beside them. Without the permission there is a fourth step, the ⌘V that auto-paste would save.
struct OnboardingPracticeSteps: View {
    var appState: AppState
    @Environment(\.pestoAccent) private var accent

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
                ShortcutKeycaps(label: OnboardingView.shortcutLabel)
                Text("opens your shelf.")
                Spacer(minLength: 0)
                Button("Change Shortcut\u{2026}") {
                    appState.pendingSettingsSection = SettingsSection.shortcuts.rawValue
                    appState.openSettingsFromOverlay?()
                }
                .buttonStyle(.pestoLink)
                .font(.callout)
            }
            row(3) {
                Keycap(symbol: "Return ↩")
                Text(isGranted ? "pastes the clip. So does a double-click."
                    : "copies the clip. So does a double-click.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !isGranted {
                row(4) {
                    ShortcutKeycaps(label: "⌘V")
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
                .foregroundStyle(accent)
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
            Text(OnboardingDemo.sample).fontWeight(.medium)
            Spacer(minLength: 8)
            Button(practice.hasCopied ? "Copied" : "Copy") {
                appState.copyWelcomeSample(OnboardingDemo.sample)
            }
            .accessibilityIdentifier(AccessibilityID.onboardingCopySampleButton)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .welcomeCard(radius: 12)
    }

    private var field: some View {
        @Bindable var practice = practice
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return OnboardingPracticeField(text: $practice.text, focusRequest: practice.focusRequest) { clip in
            practice.land(clip)
        }
        .overlay(alignment: .topLeading) {
            if practice.text.isEmpty {
                Text(practice.landedWithoutText ? "It landed. This field only shows text." : "Your clip lands here")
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
        .frame(height: isGranted ? 84 : 44)
        .background(Color(nsColor: .textBackgroundColor), in: shape)
        .overlay(shape.strokeBorder(accent, lineWidth: 2))
        .padding(.top, 4)
    }
}
