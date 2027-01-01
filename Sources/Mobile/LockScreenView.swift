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
