// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The first-run welcome (ADR 0057): three steps moved by Continue, a swipe or a dot, with Skip on every step. It
/// asks iOS for no permission and fetches nothing while it is open.
struct WelcomeView: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(\.pestoSurface) private var ground
    @Environment(\.pestoAccent) private var accent
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var model = WelcomeModel()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                pages
                    .simultaneousGesture(swipe)
                    .accessibilityAction(named: Text("Back")) { model.goToPreviousStep() }
                footer
            }
            .background(ground.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.canGoBack {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back") { model.goToPreviousStep() }
                            .accessibilityIdentifier(MobileAccessibilityID.welcomeBack)
                    }
                }
                if !hidesSkip {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Skip") { appState.closeWelcome() }
                            .keyboardShortcut(.cancelAction)
                            .accessibilityIdentifier(MobileAccessibilityID.welcomeSkip)
                    }
                }
            }
        }
        .accessibilityAction(.escape) { appState.closeWelcome() }
        .modifier(BackArrowKey(isEnabled: UIDevice.current.userInterfaceIdiom == .pad, back: model.goToPreviousStep))
    }

    /// At accessibility sizes the last step drops Skip, since Not Now does the same.
    private var hidesSkip: Bool {
        typeSize.isAccessibilitySize && model.step == .sync
    }

    /// The three steps sit side by side and the row slides to the one in view; the others are hidden from VoiceOver
    /// and the screen, so a step that is not shown is not in the accessibility tree either.
    private var pages: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                ForEach(WelcomeStep.allCases, id: \.self) { step in
                    page(step)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .accessibilityHidden(step != model.step)
                        .allowsHitTesting(step == model.step)
                }
            }
            .offset(x: -CGFloat(model.step.rawValue - 1) * proxy.size
                .width * (layoutDirection == .rightToLeft ? -1 : 1))
            .animation(Motion.animation(.pestoMove), value: model.step)
        }
        .clipped()
    }

    @ViewBuilder
    private func page(_ step: WelcomeStep) -> some View {
        switch step {
        case .keep: WelcomeKeepStep(isActive: model.step == .keep)
        case .choices: WelcomeChoicesStep(isActive: model.step == .choices)
        case .sync: WelcomeSyncStep(isActive: model.step == .sync)
        }
    }

    private var footer: some View {
        VStack(spacing: 16) {
            if !typeSize.isAccessibilitySize { dots }
            VStack(spacing: 12) {
                if model.step == .sync {
                    if appState.sync?.isEnabled == true {
                        Button { appState.closeWelcome() } label: { buttonLabel("Done") }
                            .buttonStyle(.pestoProminent)
                            .keyboardShortcut(.defaultAction)
                            .accessibilityIdentifier(MobileAccessibilityID.welcomeNotNow)
                    } else {
                        Button { appState.closeWelcome(startingSync: true) } label: { buttonLabel("Turn On Sync") }
                            .buttonStyle(.pestoProminent)
                            .keyboardShortcut(.defaultAction)
                            .accessibilityIdentifier(MobileAccessibilityID.welcomeTurnOnSync)
                        Button { appState.closeWelcome() } label: { buttonLabel("Not Now") }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.roundedRectangle(radius: 9))
                            .accessibilityIdentifier(MobileAccessibilityID.welcomeNotNow)
                    }
                } else {
                    Button { advance() } label: { buttonLabel("Continue") }
                        .buttonStyle(.pestoProminent)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier(MobileAccessibilityID.welcomeContinue)
                }
            }
            .controlSize(.large)
            .frame(maxWidth: 420)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
    }

    private func buttonLabel(_ title: LocalizedStringKey) -> some View {
        Text(title).frame(maxWidth: .infinity, minHeight: 28)
    }

    /// One adjustable element for VoiceOver; for touch each dot is a 44-point target that overlaps its neighbors' empty
    /// margins, so the capsules keep their look and spacing.
    private var dots: some View {
        HStack(spacing: -8) {
            ForEach(WelcomeStep.allCases, id: \.self) { step in
                Button { jump(to: step) } label: {
                    Capsule()
                        .fill(step.rawValue <= model.step.rawValue ? accent : Color.primary.opacity(0.25))
                        .frame(width: 28, height: 4)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: 44)
        .padding(.vertical, -8)
        .animation(Motion.animation(.pestoQuick), value: model.step)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Steps"))
        .accessibilityValue(Text(model.stepValue))
        .accessibilityIdentifier(MobileAccessibilityID.welcomeDots)
        .accessibilityAdjustableAction { direction in
            model.adjust(direction == .increment ? .increment : .decrement)
        }
    }

    private func jump(to step: WelcomeStep) {
        model.jump(to: step)
    }

    private func advance() {
        model.goToNextStep()
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24).onEnded { drag in
            guard let swipe = StepSwipe(
                width: drag.translation.width, height: drag.translation.height,
                rightToLeft: layoutDirection == .rightToLeft
            ) else { return }
            model.swipe(swipe)
        }
    }
}

private struct BackArrowKey: ViewModifier {
    @Environment(\.layoutDirection) private var layoutDirection
    let isEnabled: Bool
    let back: () -> Void

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .focusable()
                .focusEffectDisabled()
                .onKeyPress(layoutDirection == .rightToLeft ? .rightArrow : .leftArrow) {
                    back()
                    return .handled
                }
        } else {
            content
        }
    }
}
