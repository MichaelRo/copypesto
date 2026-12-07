// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

extension OnboardingView {
    /// Each dot is a button for a step already reached; one adjustable element for VoiceOver.
    var progressDots: some View {
        let current = progress.screen.rawValue
        return HStack(spacing: 0) {
            ForEach(OnboardingProgress.Screen.allCases, id: \.self) { step in
                let reachable = navigation.canJump(to: step.rawValue)
                Button { show(step) } label: {
                    Capsule()
                        .fill(step.rawValue <= current ? accent : Color.primary.opacity(0.4))
                        .frame(width: 28, height: 4)
                        .padding(.horizontal, 4)
                        .frame(height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointerStyle(reachable && step.rawValue != current ? .link : nil)
                .help(reachable ? "Go to step \(step.rawValue)" : "")
            }
        }
        .padding(.vertical, -8)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Steps")
        .accessibilityValue(String(localized: "Step \(current) of \(OnboardingProgress.stepCount)"))
        .accessibilityIdentifier(AccessibilityID.onboardingDots)
        .accessibilityAction {
            var moved = navigation
            guard moved.adjust(.increment) else { return }
            show(OnboardingProgress.Screen(rawValue: moved.current) ?? .shelf)
        }
        .accessibilityAdjustableAction { direction in
            var moved = navigation
            guard moved.adjust(direction == .increment ? .increment : .decrement) else { return }
            show(OnboardingProgress.Screen(rawValue: moved.current) ?? .shelf)
        }
    }

    func show(_ target: OnboardingProgress.Screen) {
        guard navigation.jump(to: target.rawValue) else { return }
        var next = progress
        next.show(target)
        withAnimation(Motion.animation(.pestoMove)) {
            shelfIntroduced = next.shelfIntroduced
            pastingConfirmed = next.pastingConfirmed
        }
    }
}
