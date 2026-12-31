// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI

/// The one place a backup is set up: where the file goes, how it is protected, and whether it keeps itself up to date.
struct AutoBackupSheet: View {
    private enum Protection: String, CaseIterable, Identifiable {
        case recoveryKey = "Recovery key only"
        case passphrase = "Passphrase"

        var id: Self {
            self
        }
    }

    private enum Place: String, CaseIterable, Identifiable {
        case iCloud = "iCloud Drive"
        case other = "Another folder"

        var id: Self {
            self
        }
    }

    let container: ModelContainer
    let onClose: () -> Void
    @Environment(AppState.self) private var appState: AppState
    @State private var protection = Protection.recoveryKey
    @State private var passphrase = ""
    @State private var repeated = ""
    @State private var place: Place
    @State private var otherFolder: URL?
    @State private var includeSecrets = false
    @State private var automatic = true
    @State private var working = false
    @State private var recoveryKey: String?
    @State private var recoveryStored = false
    @State private var message: String?
    private let iCloudFolder: URL?

    /// `iCloudFolder` is where iCloud Drive keeps the file; nil when this Mac has none (or in a test run).
    init(
        container: ModelContainer,
        iCloudFolder: URL? = AutoBackupSheet.suggestedFolder,
        onClose: @escaping () -> Void
    ) {
        self.container = container
        self.onClose = onClose
        self.iCloudFolder = iCloudFolder
        _place = State(initialValue: iCloudFolder == nil ? .other : .iCloud)
    }

    private var folder: URL? {
        place == .iCloud ? iCloudFolder : otherFolder
    }

    private var strength: PassphraseStrength {
        PassphraseStrength.evaluate(passphrase)
    }

    private var protectionIsReady: Bool {
        protection == .recoveryKey || (strength.isAcceptable && passphrase == repeated)
    }

    private var canTurnOn: Bool {
        protectionIsReady && folder != nil && !working
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Set Up Backup").font(.title3.weight(.semibold))
            if let recoveryKey {
                RecoveryKeyNotice(key: recoveryKey, stored: $recoveryStored)
                HStack {
                    Spacer()
                    Button("Done", action: onClose)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!recoveryStored)
                }
            } else {
                form
            }
        }
        .padding(20)
        .frame(width: 480)
        .onChange(of: appState.isHistoryLocked) { _, locked in if locked, recoveryKey != nil { onClose() } }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            placeChooser
            Picker("Protect it with", selection: $protection) {
                ForEach(Protection.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier(AccessibilityID.settingsChoice("autoBackup", "protection"))
            if protection == .passphrase {
                SecureField("Passphrase", text: $passphrase)
                    .accessibilityIdentifier(AccessibilityID.backupPassphraseField)
                SecureField("Repeat passphrase", text: $repeated)
                    .accessibilityIdentifier(AccessibilityID.backupRepeatField)
                Text(strengthText).pestoCaption()
            } else {
                Text(
                    (existingKeyExists
                        ? "Pesto shows your recovery key next. "
                        : "Pesto makes a long random recovery key and shows it next. ") +
                        "Keep it in your password manager: it is the only thing that opens the file, " +
                        "and you can show it again here later."
                )
                .pestoCaption()
            }
            Toggle("Include clips that hold secrets (card numbers, keys)", isOn: $includeSecrets)
                .pestoCheckboxToggleStyle()
            Text(
                "Copies kept from a password manager are never included. The previous copy beside the file is one " +
                    "backup behind, so a clip you delete stays in it until the next backup."
            )
            .pestoCaption()
            Toggle("Back up automatically", isOn: $automatic)
                .pestoCheckboxToggleStyle()
            Text(
                "A few minutes after you copy, and at most once an hour. Off, the file changes only when you choose " +
                    "Back Up Now."
            )
            .pestoCaption()
            Text(
                "The file is encrypted on this Mac before it is saved, so the folder's provider sees only scrambled " +
                    "bytes. Pesto remembers how to write it, so it does not ask again; you need the " +
                    "\(protection == .passphrase ? "passphrase or the recovery key" : "recovery key") only to restore."
            )
            .pestoCaption()
            if let message { Text(message).font(.caption).foregroundStyle(Color.statusWarning) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onClose).keyboardShortcut(.cancelAction)
                Button("Set Up") { Task { await turnOn() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canTurnOn)
                    .accessibilityIdentifier(AccessibilityID.backupSaveButton)
            }
        }
    }

    @ViewBuilder
    private var placeChooser: some View {
        if iCloudFolder != nil {
            Picker("Keep the file in", selection: $place) {
                ForEach(Place.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier(AccessibilityID.settingsChoice("autoBackup", "place"))
        }
        if place == .iCloud {
            Text("A folder named Pesto in your iCloud Drive.").pestoCaption()
        } else {
            HStack {
                Button("Choose Folder\u{2026}", action: chooseFolder)
                Text(otherFolder?.path ?? "No folder chosen").pestoQuiet().lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private var strengthText: String {
        if !passphrase.isEmpty, passphrase != repeated, repeated.count >= passphrase.count {
            return "The two passphrases are different."
        }
        return switch strength {
        case .tooShort: "Use at least 12 characters, or four words."
        case .weak: "Too easy to guess. Try a few unrelated words."
        case .fair: "Not strong enough yet. Four unrelated words work well, or use a recovery key."
        case .strong: "Strong."
        }
    }

    /// A test run never looks at the real iCloud Drive.
    private static var suggestedFolder: URL? {
        RuntimeConfiguration.current.mode == .normal ? AutoBackupSettings.iCloudDriveFolder() : nil
    }

    private func chooseFolder() {
        #if DEBUG
        if RuntimeConfiguration.current.mode == .uiTest,
           let path = ProcessInfo.processInfo.environment["PESTO_UITEST_BACKUP_FOLDER"],
           !path.isEmpty
        {
            otherFolder = URL(fileURLWithPath: path, isDirectory: true)
            return
        }
        #endif
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = "Choose the folder for the backup file"
        if panel.runModal() == .OK { otherFolder = panel.url }
    }

    private var existingKeyExists: Bool {
        AutoBackupSettings().isEnabled || AppDefaults.store.integer(forKey: BackupCoordinator.sequenceKey) > 0
    }

    private func turnOn() async {
        guard let folder, await appState.unlockHistoryIfNeeded(),
              await appState.openKeys(.backup(), for: .backup) else { return }
        if protection == .recoveryKey, existingKeyExists || (try? BackupKeyStore().existingKey()) != nil {
            guard await HistoryLockPolicy.permitsSensitiveAction(
                using: UserAuthenticator.current,
                reason: String(localized: "Show the recovery key for your Pesto backups"),
                requireFresh: true
            ) else { return }
            appState.noteFreshAuthentication()
        }
        working = true
        defer { working = false }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let service = AutoBackupHolder.service ?? AutoBackupService(container: container)
            AutoBackupHolder.service = service
            let result = try await service.enable(
                passphrase: protection == .passphrase ? passphrase : nil,
                folder: folder,
                includeSensitive: includeSecrets,
                automatic: automatic
            )
            if case .written = result.outcome {
                if let key = result.recoveryKey, !appState.isHistoryLockedNow() { recoveryKey = key } else { onClose() }
            } else {
                service.disable()
                message = "The first backup could not be written to that folder. Choose another one."
            }
        } catch {
            message = "Couldn’t turn it on. \(BackupMessages.text(for: error))"
        }
    }
}
