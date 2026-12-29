// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct OnboardingPracticePage: View {
    var appState: AppState
    @Binding var deferredLoginItem: Bool
    let back: () -> Void
    let done: () -> Void
    @State private var showsMoreOptions = false
    @State private var returnFinishes = false
    @AccessibilityFocusState private var headingFocused: Bool
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorScheme) private var scheme

    private var practice: WelcomePractice {
        appState.welcomePractice
    }

    private var isGranted: Bool {
        appState.hasAccessibilityPermission
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        heading
                        OnboardingPracticeSteps(appState: appState, finish: returnCloses ? done : nil)
                            .padding(.top, 20)
                        if !isGranted { accessOffer.padding(.top, 16) }
                        if PasteboardCaptureAccess.current().asksOrWillAsk { clipboardNote.padding(.top, 14) }
                        Spacer(minLength: 20)
                        choices
                    }
                    .padding(.bottom, 12)
                    .frame(minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            footer
        }
        .padding(.horizontal, 36)
        .padding(.top, 44)
        .padding(.bottom, 24)
        .tint(accent)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.onboardingPracticePage)
        .onAppear {
            practice.appear(takesKeyboard: !AssistiveNavigation.isOn)
            headingFocused = true
        }
        .onDisappear { practice.disappear() }
        .onChange(of: practice.hasLanded) { _, landed in
            if landed { Announcer.announce(landedMessage) }
        }
        .onChange(of: isGranted) { practice.startOver() }
        .task(id: practice.hasLanded) { await letReturnFinish() }
        .sheet(isPresented: $showsMoreOptions) { OnboardingMoreOptions(appState: appState) }
    }

    /// Return picked the clip a moment ago: a second press, or a held key, must not also close the welcome.
    private func letReturnFinish() async {
        returnFinishes = false
        guard practice.hasLanded else { return }
        try? await Task.sleep(for: .seconds(1))
        if !Task.isCancelled { returnFinishes = true }
    }

    /// Without the permission the green button is Turn On, so Return must not close the page.
    private var returnCloses: Bool {
        returnFinishes && isGranted
    }

    // MARK: - Heading

    private var landedTitle: String {
        isGranted ? String(localized: "That\u{2019}s it. It works like this in any app.")
            : String(localized: "It works. Want to skip step 4?")
    }

    private var landedMessage: String {
        [landedTitle, OnboardingPracticeSteps.notShown(practice.received)].compactMap(\.self).joined(separator: " ")
    }

    @ViewBuilder
    private var heading: some View {
        if isGranted {
            Label("Pesto can paste for you", systemImage: "checkmark.circle.fill")
                .font(.callout.weight(.medium))
                .foregroundStyle(accent)
                .padding(.bottom, 8)
        }
        Text(isGranted && practice.hasLanded ? landedTitle : String(localized: "Try it here"))
            .font(.title.bold())
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($headingFocused)
    }

    // MARK: - Without the permission

    private var accessOffer: some View {
        let amber = Color.welcomeAmber(scheme)
        return HStack(spacing: 12) {
            Image(systemName: practice.hasLanded ? "wand.and.stars" : "exclamationmark.circle.fill")
                .font(.title2)
                .foregroundStyle(amber)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(practice.hasLanded ? landedTitle : String(localized: "Auto-paste is off")).font(.headline)
                Text(practice.hasLanded ? "With auto-paste, you stop at Return."
                    : "Turn it on and Pesto does step 4 for you.")
                    .font(.callout)
                    .foregroundStyle(.primary.opacity(0.85))
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Turn On\u{2026}") { AccessibilityPermission.turnOn() }
                .buttonStyle(.pestoProminent)
                .controlSize(.large)
                .accessibilityIdentifier(AccessibilityID.onboardingTurnOnButton)
        }
        .padding(14)
        .welcomeCallout(amber, radius: 14)
        .accessibilityElement(children: .contain)
    }

    private var clipboardNote: some View {
        Text("macOS will also ask whether Pesto may read what you copy. Choose Allow, or it cannot remember.")
            .font(.subheadline)
            .foregroundStyle(.primary.opacity(0.78))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier(AccessibilityID.onboardingPasteboardNote)
    }

    // MARK: - Choices

    private var choices: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Check these settings")
                .font(.callout.weight(.medium))
                .foregroundStyle(.primary.opacity(0.78))
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, 14)
            VStack(spacing: 0) {
                if appState.authenticationAvailability != .unavailable {
                    OnboardingLockToggle().padding(.horizontal, 14).padding(.vertical, 9)
                    Divider().padding(.horizontal, 14)
                }
                VStack(alignment: .leading, spacing: 4) {
                    LoginItemToggle(
                        title: "Launch Pesto at login",
                        caption: String(localized: "Pesto keeps only what you copy while it runs."),
                        deferredDefault: $deferredLoginItem
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                Divider().padding(.horizontal, 14)
                moreOptionsRow
            }
            .pestoSwitchToggleStyle()
            .controlSize(.small)
            .welcomeCard()
        }
    }

    private var moreOptionsRow: some View {
        Button { showsMoreOptions = true } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("More Options\u{2026}").font(.body)
                    Text("Other devices, link previews, how long to keep clips, updates").pestoCaption()
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .pestoQuiet()
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(AccessibilityID.onboardingMoreOptions)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            Button("Back", action: back)
                .buttonStyle(WelcomeQuietButtonStyle())
                .keyboardShortcut("[", modifiers: .command)
                .help("Go back a page (⌘[)")
                .accessibilityIdentifier(AccessibilityID.onboardingBackButton)
            Spacer()
            HStack(spacing: 6) {
                Image("MenuBarIcon").renderingMode(.template).resizable().scaledToFit().frame(width: 15, height: 15)
                Text("Pesto stays in your menu bar.")
            }
            .font(.caption)
            .foregroundStyle(.primary.opacity(0.78))
            .accessibilityElement(children: .combine)
            Spacer()
            doneButton
        }
        .padding(.top, 12)
    }

    @ViewBuilder
    private var doneButton: some View {
        let button = Button("Done", action: done)
            .controlSize(.large)
            .keyboardShortcut(returnCloses ? .defaultAction : KeyboardShortcut(.return, modifiers: .command))
            .accessibilityIdentifier(AccessibilityID.onboardingDoneButton)
        if isGranted { button.buttonStyle(.pestoProminent) } else { button.buttonStyle(WelcomeQuietButtonStyle()) }
    }
}

private struct OnboardingLockToggle: View {
    @AppStorage(Setting.biometricLockEnabled) private var isOn: Bool
    private let lockMethod = LockMethod.current()

    var body: some View {
        Toggle(isOn: HistoryLockSwitch.binding($isOn)) {
            VStack(alignment: .leading, spacing: 1) {
                Text(lockMethod.settingsToggleTitle)
                Text("Covers your clips until you unlock them.").pestoCaption()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier(AccessibilityID.onboardingLockToggle)
    }
}
