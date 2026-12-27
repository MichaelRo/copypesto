// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Sync needs iCloud Keychain and it is off (or has not delivered the key).
struct SyncKeychainOffSheet: View {
    let controller: SyncController

    var body: some View {
        SyncSheetFrame(title: "iCloud Keychain Is Off") {
            Text(verbatim: SyncCopy.keychainOffLead)
            Text("Turn it on in System Settings, or join with a recovery key instead.").pestoCaption()
        } actions: {
            Button("Enter Recovery Key\u{2026}") { controller.beginRecoveryKeyEntry() }
            Button("Open System Settings") { SystemSettingsLink.openAppleAccount() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.pestoProminent)
        }
    }
}

/// A build or folder without iCloud Keychain: the key comes from another device or from a recovery key. A code an
/// iPhone or iPad scans comes first, then the words, then the recovery key (ADR 0017).
struct SyncNeedsKeySheet: View {
    let controller: SyncController

    var body: some View {
        SyncSheetFrame(title: "This Mac Needs the Key") {
            Text(verbatim: SyncCopy.needsKeyLead(controller.keyMode))
            option(
                "Show a pairing code", "Scan it with Pesto on an iPhone or iPad that\u{2019}s already in your sync.",
                symbol: "qrcode", id: AccessibilityID.syncShowPairingCodeButton
            ) { controller.showPairingCode() }
            option(
                "Compare words with another device",
                "It shows a request, and you check that the words on both screens match.",
                symbol: "text.word.spacing", id: AccessibilityID.syncAskAnotherMacButton
            ) { controller.askAnotherMac() }
            option(
                "Enter a recovery key", "The key you saved when sync was turned on.", symbol: "key",
                id: AccessibilityID.syncEnterRecoveryKeyButton
            ) { controller.beginRecoveryKeyEntry() }
        } actions: {
            Button("Cancel", role: .cancel) { controller.cancelFlow() }.keyboardShortcut(.cancelAction)
        }
    }

    private func option(
        _ title: LocalizedStringKey, _ detail: LocalizedStringKey, symbol: String, id: String,
        action: @escaping () -> Void
    )
    -> some View {
        SyncOptionRow(title: Text(title), detail: Text(detail), symbol: symbol, action: action)
            .accessibilityIdentifier(id)
    }
}

struct SyncEnterKeySheet: View {
    let controller: SyncController
    @State private var text = ""

    var body: some View {
        SyncSheetFrame(title: "Enter the Recovery Key") {
            Text("The key shown when sync was turned on, or after Reset Sync.")
            TextField("Recovery key", text: $text)
                .font(.system(.body, design: .monospaced))
                .accessibilityIdentifier(AccessibilityID.syncRecoveryKeyField)
        } actions: {
            Button("Cancel", role: .cancel) { controller.cancelFlow() }.keyboardShortcut(.cancelAction)
            Button("Continue") { Task { await controller.useRecoveryKey(text) } }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.pestoProminent)
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
}
