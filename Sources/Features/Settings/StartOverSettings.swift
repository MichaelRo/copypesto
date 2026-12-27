// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Clear Everything, last in Data: it removes the history, the collections and the snippets, and it is the one place
/// that has to say what happens to a backup (kept and paused, or deleted with it).
struct StartOverSettings: View {
    @Environment(AppState.self) private var appState: AppState
    @State private var snapshot: PrivacySnapshot?
    @State private var confirmingClear = false
    @State private var message: String?

    private var startOverMessage: String {
        let clipCount = snapshot?.clipCount ?? 0
        var message = String(localized: "This deletes all \(clipCount) clips, including pinned ones.")
        message += " Every collection and snippet goes too. It can\u{2019}t be undone."
        if appState.syncController?.isEnabled == true { message += " " + SyncCopy.clearStaysHere }
        if hasBackup {
            message += " Keeping the backup leaves its file as it is and pauses automatic backup until you resume it;"
            message += " deleting it removes the file too."
        }
        return message
    }

    private var hasBackup: Bool {
        AutoBackupSettings().isEnabled
    }

    var body: some View {
        Section {
            Button("Clear Everything…", role: .destructive) { confirmingClear = true }
                .accessibilityIdentifier(AccessibilityID.clearEverythingButton)
                .settingsRow("Clear Everything")
            if let message { Text(message).pestoCaption() }
        } header: {
            Text("Start over")
        } footer: {
            HStack(spacing: 6) {
                Text("Removes all clips, collections, and snippets. Your settings stay.")
                    .pestoCaption()
                InfoPopoverButton(
                    "Start over",
                    message: """
                    Removes every clip, pinned ones too, every collection and every snippet, along with previews and \
                    the last-clip file. Your settings stay. It asks for Touch ID or your password first.
                    """
                )
            }
        }
        .followsHistory($snapshot)
        .alert("Clear everything?", isPresented: $confirmingClear) {
            Button("Cancel", role: .cancel) {}
            if hasBackup {
                Button("Clear and Keep Backup", role: .destructive) {
                    Task { await clearEverything(deleteBackup: false) }
                }
                Button("Clear and Delete Backup", role: .destructive) {
                    Task { await clearEverything(deleteBackup: true) }
                }
            } else {
                Button("Clear Everything", role: .destructive) { Task { await clearEverything(deleteBackup: false) } }
            }
        } message: {
            Text(startOverMessage)
        }
    }

    private func clearEverything(deleteBackup: Bool) async {
        let authenticator = UserAuthenticator.current
        if authenticator.canAuthenticate(),
           await !AuthenticationGrace.shared.verify(
               using: authenticator, reason: "Clear everything Pesto has saved", requireFresh: true
           )
        {
            message = "Nothing was cleared."
            return
        }
        // The key says which files are this Mac's, so without it none could be deleted.
        if deleteBackup, await !appState.openKeys(.backup(), for: .backup) {
            message = "Nothing was cleared."
            return
        }
        do {
            let removed = try await appState.clearEverything?() ?? 0
            let backupHandled = await AutoBackupHolder.service?.afterClearEverything(deleteBackup: deleteBackup) ?? true
            message = String(localized: "Cleared \(removed) clips.")
            if !backupHandled {
                message? += " " + String(localized: """
                The backup couldn\u{2019}t be deleted, so it is paused. Delete it in Finder, and the file marked \
                \u{201C}previous\u{201D} beside it.
                """)
            }
        } catch {
            message = ErrorSentence.joined(String(localized: "Couldn\u{2019}t clear everything."), error)
        }
        snapshot = await appState.privacySnapshot?()
    }
}
