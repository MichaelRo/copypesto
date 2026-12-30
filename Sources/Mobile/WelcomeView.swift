// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The first-run welcome (ADR 0012): two pages mirroring Mac's flow (how Pesto captures on iPhone/iPad, then Sync and
/// quick setup choices), navigated by Continue/Back or horizontal swipe. It asks iOS for no permission and fetches
/// nothing while it is open.
struct WelcomeView: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(\.pestoSurface) private var ground
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var model: WelcomeModel
    @State private var isPresentingChildSheet = false

    init(isFirstRun: Bool = true) {
        _model = State(initialValue: WelcomeModel(isFirstRun: isFirstRun))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                pages
                    .simultaneousGesture(swipe)
                    .modifier(BackAccessibilityAction(enabled: model.canGoBack, back: model.goToPreviousStep))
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
                if model.step == .keep {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Skip") { appState.closeWelcome() }
                            .accessibilityIdentifier(MobileAccessibilityID.welcomeSkip)
                    }
                }
            }
        }
        // Persistent Esc / iPad Back shortcuts suppressed while a child sheet (More Options / Keyboard setup) is open.
        .background {
            if !isPresentingChildSheet {
                Button("Close") { appState.closeWelcome() }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .focusable(false)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                if UIDevice.current.userInterfaceIdiom == .pad, model.canGoBack {
                    Button("Back") { model.goToPreviousStep() }
                        .keyboardShortcut(layoutDirection == .rightToLeft ? .rightArrow : .leftArrow, modifiers: [])
                        .opacity(0)
                        .focusable(false)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    Button("Back") { model.goToPreviousStep() }
                        .keyboardShortcut("[", modifiers: .command)
                        .opacity(0)
                        .focusable(false)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityAction(.escape) {
            if !isPresentingChildSheet { appState.closeWelcome() }
        }
    }

    /// Both steps sit side by side and slide into view; SwiftUI mirrors both `HStack` and `.offset(x:)` automatically
    /// in right-to-left locales. The inactive step is hidden from VoiceOver and hit testing.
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
            .offset(x: -CGFloat(model.step.rawValue - 1) * proxy.size.width)
            .animation(Motion.animation(.pestoMove), value: model.step)
        }
        .clipped()
    }

    @ViewBuilder
    private func page(_ step: WelcomeStep) -> some View {
        switch step {
        case .keep: WelcomeKeepStep(isActive: model.step == .keep)
        case .setup: WelcomeSetupStep(
                isActive: model.step == .setup,
                isPresentingChildSheet: $isPresentingChildSheet
            )
        }
    }

    private var footer: some View {
        VStack(spacing: 0) {
            if model.step == .setup {
                Button { appState.closeWelcome() } label: { buttonLabel("Done") }
                    .buttonStyle(.pestoProminent)
                    .modifier(DefaultActionShortcut(enabled: !isPresentingChildSheet))
                    .accessibilityIdentifier(MobileAccessibilityID.welcomeDone)
            } else {
                Button { model.goToNextStep() } label: { buttonLabel("Continue") }
                    .buttonStyle(.pestoProminent)
                    .modifier(DefaultActionShortcut(enabled: !isPresentingChildSheet))
                    .accessibilityIdentifier(MobileAccessibilityID.welcomeContinue)
            }
        }
        .controlSize(.large)
        .frame(maxWidth: 420)
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
    }

    private func buttonLabel(_ title: LocalizedStringKey) -> some View {
        Text(title).frame(maxWidth: .infinity, minHeight: 34)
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

private struct DefaultActionShortcut: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.keyboardShortcut(.defaultAction)
        } else {
            content
        }
    }
}

private struct BackAccessibilityAction: ViewModifier {
    let enabled: Bool
    let back: () -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.accessibilityAction(named: Text("Back"), back)
        } else {
            content
        }
    }
}
