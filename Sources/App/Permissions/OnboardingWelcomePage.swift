// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct OnboardingWelcomePage: View {
    enum Access {
        case off, stillOff, lost, granted, alreadyOn

        var isOn: Bool {
            self == .granted || self == .alreadyOn
        }
    }

    enum Focus {
        case demo, mainButton
    }

    let access: Access
    var isCompact = false
    let isBusy: Bool
    let failure: (message: String, retry: () -> Void)?
    let turnOn: () -> Void
    let goOn: () -> Void
    private let shortcut = ShelfShortcut()
    @AccessibilityFocusState private var headingFocused: Bool
    /// With keyboard navigation on, the ring starts on the answer Return gives, not on the first control.
    @FocusState private var focus: Focus?
    @Environment(\.pestoAccent) private var accent
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    brand
                    OnboardingDemo(height: isCompact || typeSize.isAccessibilitySize ? 210 : 232, focus: $focus)
                        .padding(.top, 18)
                    Text("Find what you copied. Paste it again.")
                        .font(.title.bold())
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($headingFocused)
                        .padding(.top, 22)
                    VStack(spacing: 2) {
                        Text(howToOpen(shortcut.label)).accessibilityLabel(howToOpen(shortcut.spoken))
                        Text("Pesto keeps your clips encrypted on this Mac.")
                    }
                    .foregroundStyle(.primary.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            Spacer(minLength: 0)
            permissionCard
        }
        .padding(.horizontal, 36)
        .padding(.top, 44)
        .padding(.bottom, 28)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.onboardingWelcomePage)
        .onAppear {
            headingFocused = true
            focus = .mainButton
        }
    }

    private func howToOpen(_ keys: String) -> String {
        keys.isEmpty ? String(localized: "Open the shelf from Pesto\u{2019}s menu bar icon, then double-click a clip.")
            : String(localized: "Press \(keys) in any app, then double-click a clip.")
    }

    private var brand: some View {
        HStack(spacing: 11) {
            Image("AppIconBasil").resizable().frame(width: 40, height: 40)
            Image("PestoWordmark")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: 27)
                .foregroundStyle(Color(hex: scheme == .dark ? BrandPalette.parmesan : BrandPalette.accentLight) ??
                    accent)
                .offset(y: 3)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pesto")
        .accessibilityAddTraits(.isImage)
    }

    private var permissionCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            if access.isOn { granted } else { invitation }
            if let failure {
                Text(failure.message)
                    .font(.callout)
                    .foregroundStyle(Color.statusBad)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .welcomeCallout(accent)
    }

    @ViewBuilder
    private var granted: some View {
        Label {
            Text(access == .alreadyOn ? "Auto-paste is already on" : "Pesto can paste for you")
        } icon: {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(accent)
        }
        .font(.title3.weight(.semibold))
        Text(
            access == .alreadyOn
                ? "You allowed Pesto before, so nothing needs setting up. A clip you pick lands where you were typing."
                : "Pick a clip and it lands where you were typing."
        )
        .lineSpacing(1.5)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 6)
        mainButton(String(localized: "Continue"), action: goOn)
            .buttonStyle(.pestoProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(isBusy)
            .accessibilityIdentifier(AccessibilityID.onboardingContinueButton)
            .padding(.top, 16)
    }

    @ViewBuilder
    private var invitation: some View {
        Text(invitationTitle)
            .font(.title3.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
        Text(invitationText)
            .lineSpacing(1.5)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
        HStack(spacing: 10) {
            Button(action: goOn) { Text("Not Now").frame(minWidth: 80) }
                .buttonStyle(WelcomeQuietButtonStyle())
                .keyboardShortcut("]", modifiers: .command)
                .help("Go on without auto-paste (⌘])")
                .accessibilityIdentifier(AccessibilityID.onboardingNotNowButton)
            mainButton(String(localized: "Turn On in System Settings\u{2026}"), action: turnOn)
                .buttonStyle(.pestoProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier(AccessibilityID.onboardingTurnOnButton)
        }
        .disabled(isBusy)
        .padding(.top, 15)
        Text(Self.warning)
            .font(.subheadline)
            .foregroundStyle(.primary.opacity(0.78))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 11)
    }

    private func mainButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: failure?.retry ?? action) {
            Text(failure == nil ? title : String(localized: "Try Again")).frame(maxWidth: .infinity)
        }
        .focused($focus, equals: .mainButton)
    }

    private var invitationTitle: LocalizedStringKey {
        switch access {
        case .stillOff: "Auto-paste isn\u{2019}t on yet"
        case .lost: "Auto-paste stopped working"
        case .off, .granted, .alreadyOn: "Let Pesto paste for you"
        }
    }

    private var invitationText: String {
        switch access {
        case .stillOff: Self.stillOff
        case .lost: Self.lost
        case .off, .granted, .alreadyOn: Self.why
        }
    }

    private static let lost = String(
        localized: """
        macOS no longer lets Pesto paste for you. Turn it on again, or press ⌘V yourself.
        """
    )

    private static let why = String(
        localized: """
        Turn on Accessibility access, and the clip you pick lands where you were typing. Without it, you press ⌘V \
        yourself.
        """
    )

    private static var stillOff: String {
        switch AccessibilityPaneStyle() {
        case .list:
            String(
                localized: """
                Find Pesto in the list and turn on its switch. Or go on without it and press ⌘V yourself.
                """
            )
        case .override:
            String(
                localized: """
                Click + under the list, open Pesto, then choose Override System Protections. Or go on without it and \
                press ⌘V yourself.
                """
            )
        }
    }

    private static var warning: String {
        switch AccessibilityPaneStyle() {
        case .list:
            String(
                localized: """
                macOS will warn that Pesto could control your Mac and see what you type. Pesto asks for it to paste \
                for you, and doesn\u{2019}t record your typing.
                """
            )
        case .override:
            String(
                localized: """
                macOS calls this Override System Protections and warns that Pesto could control your Mac and see what \
                you type. Pesto asks for it to paste for you, and doesn\u{2019}t record your typing.
                """
            )
        }
    }
}
