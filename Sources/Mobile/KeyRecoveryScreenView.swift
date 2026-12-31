// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Shown when the device Keychain key is missing, wrong, or unreachable while encrypted rows exist (ADR 0002),
/// preventing silent key minting that would permanently strand restored clips. The ways to get clips back come first,
/// starting empty last.
struct KeyRecoveryScreenView: View {
    let decision: KeyStartupDecision
    let openSyncSettings: () -> Void
    @Environment(MobileAppState.self) private var appState
    @Environment(\.pestoSurface) private var ground
    @Environment(\.pestoAccent) private var accent
    @State private var confirmsSync = false
    @State private var confirmsEmpty = false
    @State private var isChoosingFile = false
    @State private var restoring: RestoreFile?
    @State private var errorMessage: String?

    private struct RestoreFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    var body: some View {
        ZStack {
            ground.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    explanation
                    actions
                }
                .padding(32)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(.separator.opacity(0.35), lineWidth: 0.5)
                )
                .padding(24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [BackupFileType.utType, .data]) { result in
            if case let .success(url) = result { restoring = RestoreFile(url: url) }
        }
        .sheet(item: $restoring, onDismiss: finishIfRestored) { file in
            RestoreBackupSheet(file: file.url, replacesUnreadable: true)
        }
    }

    @ViewBuilder
    private var explanation: some View {
        Image(systemName: decision == .keychainUnavailable ? "key.slash" : "exclamationmark.lock")
            .font(.system(.largeTitle))
            .foregroundStyle(accent)
            .accessibilityHidden(true)
        Text(
            decision == .keychainUnavailable
                ? "Pesto can\u{2019}t open your history right now"
                : "Pesto can\u{2019}t unlock your history"
        )
        .font(.title2.weight(.semibold))
        .multilineTextAlignment(.center)
        Text(message)
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
    }

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: 10) {
            if decision == .keychainUnavailable {
                Button(action: tryAgain) { label("Try Again") }
                    .buttonStyle(.pestoProminent)
            } else {
                Button(action: chooseBackup) { label("Restore from Backup\u{2026}") }
                    .buttonStyle(.pestoProminent)
                    .accessibilityIdentifier(MobileAccessibilityID.keyRecoveryRestore)
                syncButton
                Button(action: tryAgain) { label("Try Again") }
                emptyButton
            }
        }
        if let errorMessage {
            Text(errorMessage)
                .font(.footnote)
                .foregroundStyle(Color.statusBad)
                .multilineTextAlignment(.center)
        }
    }

    private var syncButton: some View {
        Button { confirmsSync = true } label: { label("Set Up Sync\u{2026}") }
            .buttonStyle(.bordered)
            .buttonBorderShape(.roundedRectangle(radius: 7))
            .accessibilityIdentifier(MobileAccessibilityID.keyRecoverySync)
            .confirmationDialog(
                "Remove these clips and set up Sync?", isPresented: $confirmsSync, titleVisibility: .visible
            ) {
                Button("Remove and Set Up Sync", role: .destructive) {
                    startEmpty {
                        // Made now, so the page never says for a moment that the history did not open.
                        appState.madeSync()
                        openSyncSettings()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "The clips this device can\u{2019}t open are removed. This can\u{2019}t be undone. " +
                        "Then turn on Sync to bring in clips from your other synced devices."
                )
            }
    }

    private var emptyButton: some View {
        Button(role: .destructive) { confirmsEmpty = true } label: { label("Start With Empty History") }
            .accessibilityIdentifier(MobileAccessibilityID.keyRecoveryStartEmpty)
            .confirmationDialog(
                "Start with an empty history?", isPresented: $confirmsEmpty, titleVisibility: .visible
            ) {
                Button("Start With Empty History", role: .destructive) { startEmpty() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "The clips this device can\u{2019}t open are removed, and Sync is turned off here. " +
                        "This can\u{2019}t be undone."
                )
            }
    }

    /// The height goes inside the label: a frame around the button would not make it easier to hit.
    private func label(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .frame(maxWidth: 240, minHeight: TouchTarget.minimum - 10)
            .contentShape(.rect)
    }

    private var message: String {
        let ways = " " + String(
            localized: "To get your clips back, restore a backup or sync with a device that still has them."
        )
        return switch decision {
        case .keychainUnavailable:
            String(localized: "Your clips have not been changed. Try again in a moment.")
        case .keyMissingWithExistingData:
            String(
                localized: """
                This can happen after you move to a new device. Your clips came along, but this device can\u{2019}t \
                open them.
                """
            ) + ways
        default:
            String(localized: "Your clips are here, but this device can\u{2019}t open them.") + ways
        }
    }

    private func tryAgain() {
        errorMessage = nil
        if !appState.retryKeyRecovery() {
            report(String(localized: "That didn\u{2019}t work. Your clips have not been changed."))
        }
    }

    private func report(_ problem: String) {
        errorMessage = problem
        AccessibilityNotification.Announcement(problem).post()
    }

    private func chooseBackup() {
        #if DEBUG
        if LaunchMode.current == .uiTest, RuntimeConfiguration.current.keyLossFixture {
            restoring = RestoreFile(url: MobileAppState.uiTestKeyLossBackup)
            return
        }
        #endif
        isChoosingFile = true
    }

    private func startEmpty(then next: () -> Void = {}) {
        do {
            try appState.startEmptyAfterKeyLoss()
            next()
        } catch {
            report(String(localized: "Couldn\u{2019}t clear the unreadable history."))
        }
    }

    private func finishIfRestored() {
        if appState.unreadableWasReplaced { appState.finishKeyRecovery() }
    }
}
