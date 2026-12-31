// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The first sheet: what sync does, what leaves this Mac, what iCloud can see, and the one choice about secrets.
struct SyncSetUpSheet: View {
    let controller: SyncController
    @AppStorage(Setting.syncIncludesSecrets) private var includesSecrets: Bool

    var body: some View {
        SyncSheetFrame(title: controller.usesICloudDrive ? "Sync with iCloud Drive" : "Sync Through a Folder") {
            Text(verbatim: SyncCopy.intro)
            if controller.needsFolder { chooseFolder }
            VStack(alignment: .leading, spacing: 6) {
                if controller.usesICloudDrive {
                    bullet("Encrypted files go to a folder in iCloud Drive: **\(controller.folderDisplayName)**.")
                } else if !controller.needsFolder {
                    bullet("Encrypted files go to the folder you chose: **\(controller.folderDisplayName)**.")
                }
                bullet(verbatim: SyncCopy.keyLine(controller.keyMode))
                bullet(secretsLine)
                bullet("Deleting a clip on one device deletes it on all. Sync is not a backup.")
                if controller.usesICloudDrive {
                    bullet(
                        "iCloud can see how many devices you sync, file sizes and when files change, not your clips."
                    )
                } else {
                    bullet("Whoever runs the folder can see how many devices you sync and when, not your clips.")
                }
            }
            .pestoCaption()
            Toggle("Also sync clips with secrets", isOn: $includesSecrets)
                .pestoCheckboxToggleStyle()
                .accessibilityIdentifier(AccessibilityID.syncSecretsToggle)
        } actions: {
            Button("Cancel", role: .cancel) { controller.cancelFlow() }.keyboardShortcut(.cancelAction)
            Button {
                Task { await controller.turnOn() }
            } label: {
                if controller.isTurningOn {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Checking\u{2026}")
                    }
                } else {
                    Text("Turn On Sync")
                }
            }
            .disabled(controller.isTurningOn || controller.needsFolder)
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.pestoProminent)
            .accessibilityIdentifier(AccessibilityID.syncTurnOnButton)
        }
    }

    private var chooseFolder: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Label { Text(verbatim: SyncCopy.chooseFolderFirst) } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.statusWarning)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Choose Folder\u{2026}") {
                Task { await chooseFolder() }
            }
            .accessibilityIdentifier(AccessibilityID.syncChooseFolderButton)
        }
        .font(.callout)
    }

    private func chooseFolder() async {
        guard let folder = SyncFolderPanel.choose(),
              await ProtectedAction.permitted(reason: "Choose the folder for Pesto sync") else { return }
        controller.chooseFolder(folder)
    }

    private var secretsLine: Text {
        let sentence = Text("Clips with secrets stay on this Mac unless you choose")
        guard controller.keepsHere > 0 else { return sentence + Text(".") }
        return sentence + Text(": ") + Text(CountText.keptHere(controller.keepsHere)).bold() + Text(".")
    }

    private func bullet(verbatim text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\u{2022}")
            Text(verbatim: text)
        }
    }

    private func bullet(_ text: LocalizedStringKey) -> some View {
        bullet(Text(text))
    }

    private func bullet(_ text: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\u{2022}")
            text
        }
    }
}

/// A group is already there: how many clips each side has, and that nothing is deleted.
struct SyncJoinSheet: View {
    let controller: SyncController
    let thisMac: Int
    let group: Int

    var body: some View {
        SyncSheetFrame(title: "Join Sync from Your Other Devices") {
            Text("Pesto found sync from your other devices in \(controller.folderDisplayName).")
            HStack(spacing: 12) {
                count(thisMac, "clips on this Mac")
                if controller.isSurveyingGroup {
                    loadingCount("clips already synced")
                } else {
                    count(group, "clips already synced")
                }
            }
            Text("Nothing is deleted. Clips are merged both ways, and the shelf stays usable while it runs.")
                .pestoCaption()
        } actions: {
            Button("Not Now", role: .cancel) { controller.cancelFlow() }.keyboardShortcut(.cancelAction)
            Button("Join and Merge") { controller.confirmJoin() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.pestoProminent)
                .accessibilityIdentifier(AccessibilityID.syncJoinButton)
        }
    }

    private func count(_ number: Int, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(number.formatted()).font(.title2.weight(.semibold))
            Text(label).pestoCaption()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.06)))
    }

    private func loadingCount(_ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Loading\u{2026}").font(.title3.weight(.semibold)).pestoQuiet()
            }
            .frame(minHeight: 28, alignment: .leading)
            Text(label).pestoCaption()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.06)))
        .accessibilityElement(children: .combine)
    }
}

struct SyncFailedSheet: View {
    let controller: SyncController
    let message: String

    private var isRetrying: Bool {
        controller.isTurningOn || controller.isResetting
    }

    var body: some View {
        SyncSheetFrame(title: "Sync Needs Attention") {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.statusWarning)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(message)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Your clips on this Mac are untouched.")
                        .pestoCaption()
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.06)))
        } actions: {
            Button("Close", role: .cancel) { controller.cancelFlow() }.keyboardShortcut(.cancelAction)
            if controller.lastFailureRetryAction != .none {
                Button {
                    Task { await controller.retryLastFailure() }
                } label: {
                    if isRetrying {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Trying Again\u{2026}")
                        }
                    } else {
                        Text("Try Again")
                    }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.pestoProminent)
                .disabled(isRetrying)
            }
        }
    }
}
