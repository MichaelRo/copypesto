// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct OnboardingWelcomePage: View {
    let isGranted: Bool
    let askedForAccess: Bool
    let isBusy: Bool
    let error: String?
    let turnOn: () -> Void
    let goOn: () -> Void
    @Environment(\.pestoAccent) private var accent
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    brand
                    OnboardingDemo(height: typeSize.isAccessibilitySize ? 190 : 232).padding(.top, 18)
                    Text("Find what you copied. Paste it again.")
                        .font(.title.bold())
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 22)
                    Text(
                        """
                        Press \(OnboardingView.shortcutLabel) in any app, then double-click a clip.
                        Pesto keeps your clips encrypted on this Mac.
                        """
                    )
                    .foregroundStyle(.primary.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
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
            if isGranted { granted } else { invitation }
            if let error {
                Text(error)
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
        Label("Pesto can paste for you", systemImage: "checkmark.circle.fill")
            .font(.title3.weight(.semibold))
            .foregroundStyle(accent)
        Text("Pick a clip and it lands where you were typing.").padding(.top, 6)
        Button(action: goOn) { mainLabel(String(localized: "Continue")) }
            .buttonStyle(.pestoProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(isBusy)
            .accessibilityIdentifier(AccessibilityID.onboardingContinueButton)
            .padding(.top, 16)
    }

    @ViewBuilder
    private var invitation: some View {
        Text(askedForAccess ? "Auto-paste isn\u{2019}t on yet" : "Let Pesto paste for you")
            .font(.title3.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
        Text(askedForAccess ? Self.stillOff : Self.why)
            .lineSpacing(1.5)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
        HStack(spacing: 10) {
            Button(action: goOn) { Text("Not Now").frame(minWidth: 80) }
                .buttonStyle(WelcomeQuietButtonStyle())
                .keyboardShortcut(.rightArrow, modifiers: [])
                .help("Go on without auto-paste (Right Arrow)")
                .accessibilityIdentifier(AccessibilityID.onboardingNotNowButton)
            Button(action: turnOn) { mainLabel(String(localized: "Turn On in System Settings\u{2026}")) }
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

    private func mainLabel(_ title: String) -> some View {
        Text(error == nil ? title : String(localized: "Try Again")).frame(maxWidth: .infinity)
    }

    private static let why = String(
        localized: """
        Turn on Accessibility access, and the clip you pick lands where you were typing. Without it, you press ⌘V \
        yourself.
        """
    )

    private static let stillOff = String(
        localized: """
        In System Settings, click + under the list, choose Pesto in Applications and turn it on. Or go on without it: \
        you press ⌘V yourself.
        """
    )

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
