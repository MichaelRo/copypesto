// SPDX-License-Identifier: MIT
import LocalAuthentication
import PestoCore
import SwiftUI

/// Drawn instead of the library while the history is locked (ADR 0020), so no card is ever drawn under it. It asks
/// once by itself each time Pesto comes to the front, as the Mac's lock asks when it is shown; a cancelled prompt
/// is not repeated, and the button stays.
struct LockScreenView: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.pestoSurface) private var ground
    @Environment(\.pestoAccent) private var accent
    @State private var askedThisVisit = false
    @State private var biometry = DeviceAuthenticationWords.biometry()

    var body: some View {
        ZStack {
            ground.ignoresSafeArea()
            RadialGradient(
                colors: [
                    accent.opacity(colorScheme == .dark ? 0.13 : 0.10),
                    accent.opacity(0)
                ],
                center: UnitPoint(x: 0.12, y: 1.0),
                startRadius: 0,
                endRadius: 520
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)
            VStack(spacing: 18) {
                Image("PestoJar")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 76)
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
                Text("Your history is locked")
                    .font(.title2.weight(.semibold))
                if appState.historyLock.canAuthenticate {
                    Button {
                        Task { await appState.unlockHistory() }
                    } label: {
                        Label(
                            DeviceAuthenticationWords.unlockTitle(for: biometry),
                            systemImage: DeviceAuthenticationWords.symbol(for: biometry)
                        )
                    }
                    .buttonStyle(.pestoProminent)
                    .accessibilityIdentifier(MobileAccessibilityID.unlockButton)
                } else {
                    Text("This device has no passcode, so Pesto can\u{2019}t ask who you are.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Turn Off History Lock") { Task { await appState.turnOffHistoryLock() } }
                }
            }
            .padding(32)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(.separator.opacity(0.35), lineWidth: 0.5)
            )
            .padding(24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(MobileAccessibilityID.lockScreen)
        .task(id: scenePhase) { await askIfShown() }
    }

    private func askIfShown() async {
        if scenePhase == .background { askedThisVisit = false }
        guard !askedThisVisit, HistoryLockPolicy.shouldPromptAutomatically(
            isLocked: appState.isHistoryLocked, isVisible: scenePhase == .active
        ), appState.historyLock.canAuthenticate else { return }
        askedThisVisit = true
        try? await Task.sleep(for: HistoryLockPolicy.biometricStartDelay)
        guard !Task.isCancelled else { return }
        await appState.unlockHistory()
    }
}

/// Shown when the device Keychain key is missing, wrong, or unreachable while encrypted rows exist (ADR 0002),
/// preventing silent key minting that would permanently strand restored clips.
struct KeyRecoveryScreenView: View {
    let decision: KeyStartupDecision
    @Environment(MobileAppState.self) private var appState
    @Environment(\.pestoSurface) private var ground
    @Environment(\.pestoAccent) private var accent
    @State private var confirmsDiscard = false
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            ground.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: decision == .keychainUnavailable ? "key.slash" : "exclamationmark.lock")
                        .font(.system(.largeTitle))
                        .foregroundStyle(accent)
                        .accessibilityHidden(true)
                    Text(
                        decision == .keychainUnavailable
                            ? "Pesto can\u{2019}t reach your Keychain"
                            : "Pesto can\u{2019}t unlock your history"
                    )
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(Color.statusBad)
                            .multilineTextAlignment(.center)
                    }
                    if decision == .keychainUnavailable {
                        Button("Try Again") { appState.retryKeyRecovery() }
                            .buttonStyle(.pestoProminent)
                    } else {
                        Button("Try Again") { appState.retryKeyRecovery() }
                            .buttonStyle(.pestoProminent)
                        Button("Start With Empty History", role: .destructive) { confirmsDiscard = true }
                            .confirmationDialog(
                                "Start with an empty history?", isPresented: $confirmsDiscard, titleVisibility: .visible
                            ) {
                                Button("Start With Empty History", role: .destructive) {
                                    do {
                                        try appState.startEmptyAfterKeyLoss()
                                    } catch {
                                        errorMessage =
                                            String(localized: "Couldn\u{2019}t clear the unreadable history.")
                                    }
                                }
                                Button("Cancel", role: .cancel) {}
                            } message: {
                                Text(
                                    "Unreadable clips on this device will be removed. " +
                                        "You can restore a backup afterwards in Settings."
                                )
                            }
                    }
                }
                .padding(32)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(.separator.opacity(0.35), lineWidth: 0.5)
                )
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var message: String {
        switch decision {
        case .keychainUnavailable:
            "Pesto keeps the key to your clipboard history in the Keychain, and it isn\u{2019}t available right now. " +
                "Your history has not been changed."
        case .keyMissingWithExistingData:
            "The encryption key for your history is no longer in this device\u{2019}s Keychain, which can happen " +
                "after restoring from another device."
        default:
            "The encryption key in this device\u{2019}s Keychain does not open your history."
        }
    }
}
