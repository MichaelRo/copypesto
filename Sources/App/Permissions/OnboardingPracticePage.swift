// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct OnboardingPracticePage: View {
    var appState: AppState
    let loginItemChange: LoginItemChange?
    let back: () -> Void
    let done: () -> Void
    @State private var showsMoreOptions = false
    @State private var returnFinishes = false
    @Environment(\.pestoAccent) private var accent

    private var practice: WelcomePractice {
        appState.welcomePractice
    }

    private var isGranted: Bool {
        appState.hasAccessibilityPermission
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    heading
                    OnboardingPracticeSteps(appState: appState).padding(.top, 20)
                    if !isGranted { accessOffer.padding(.top, 16) }
                    if PasteboardCaptureAccess.current().asksOrWillAsk { clipboardNote.padding(.top, 14) }
                    choices.padding(.top, 20)
                }
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            Spacer(minLength: 0)
            footer
        }
        .padding(.horizontal, 36)
        .padding(.top, 44)
        .padding(.bottom, 24)
        .tint(accent)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.onboardingPracticePage)
        .onAppear { practice.appear() }
        .onDisappear { practice.disappear() }
        .onChange(of: practice.hasLanded) { _, landed in
            if landed { Announcer.announce(landedTitle) }
        }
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

    // MARK: - Heading

    private var landedTitle: String {
        isGranted ? String(localized: "That\u{2019}s it. It works like this in any app.")
            : String(localized: "It works. Want to skip step 4?")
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
    }

    // MARK: - Without the permission

    private var accessOffer: some View {
        HStack(spacing: 12) {
            Image(systemName: practice.hasLanded ? "wand.and.stars" : "exclamationmark.circle.fill")
                .font(.title2)
                .foregroundStyle(Color.statusWarning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(practice.hasLanded ? landedTitle : String(localized: "Auto-paste is off")).font(.headline)
                Text(practice.hasLanded ? "With auto-paste, Return is the last key you press."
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
        .welcomeCallout(.statusWarning, radius: 14)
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
            Text("Good to set now")
                .font(.callout.weight(.medium))
                .foregroundStyle(.primary.opacity(0.78))
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, 4)
            VStack(spacing: 0) {
                if appState.authenticationAvailability != .unavailable {
                    OnboardingLockToggle().padding(.horizontal, 14).padding(.vertical, 9)
                    Divider().padding(.leading, 14)
                }
                VStack(alignment: .leading, spacing: 4) {
                    LoginItemToggle(
                        title: "Launch Pesto at login",
                        caption: String(localized: "Pesto keeps only what you copy while it runs."),
                        change: loginItemChange
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                Divider().padding(.leading, 14)
                moreOptionsRow
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .welcomeCard()
        }
    }

    private var moreOptionsRow: some View {
        Button { showsMoreOptions = true } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("More Options\u{2026}")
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
            .keyboardShortcut(returnFinishes ? .defaultAction : KeyboardShortcut(.return, modifiers: .command))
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
