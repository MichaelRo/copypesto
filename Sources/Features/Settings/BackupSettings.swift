// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI

/// Settings → Data → Backup: a summary of where the clips are, one switch for "Back up this Mac", and what it keeps.
/// The backup is one encrypted file for this Mac, in a folder the person chose (iCloud Drive is suggested), protected
/// by a passphrase or a recovery key, kept up to date by itself unless they say otherwise (ADR 0012). Off until set up,
/// and per Mac: turning it off is how a work Mac stays out of it. Restoring is always a deliberate act.
struct BackupSettings: View {
    private enum ActiveSheet: Identifiable {
        case setUp
        case restore(URL?)
        case recoveryKey(String)

        var id: String {
            switch self {
            case .setUp: "setUp"
            case .restore: "restore"
            case .recoveryKey: "recoveryKey"
            }
        }
    }

    @Environment(AppState.self) private var appState: AppState
    @Environment(\.modelContext) private var modelContext
    @State private var sheet: ActiveSheet?
    @State private var isAsking = false
    @State private var isConfigured = AutoBackupSettings().isEnabled
    @State private var paused = AutoBackupSettings().pausedAfterClear
    @State private var pulse = 0
    @State private var automatic = AutoBackupSettings().runsAutomatically
    @State private var includesSecrets = AutoBackupSettings().includesSecrets
    @State private var problem = AutoBackupSettings().problem
    @State private var lastBackup = AutoBackupSettings().lastBackup
    @State private var confirmsTurningOff = false
    @State private var hasRecoveryKey = Self.storedKeyExists()
    @State private var status: String?
    @State private var working = false
    @State private var confirmsReplacement = false
    @State private var unreadableCount = 0
    @State private var confirmsDeletingUnreadable = false
    @State private var now = Date.now
    private let settings = AutoBackupSettings()

    var body: some View {
        Group {
            Section { BackupSummaryRow(chip: chip, now: now, sync: sync?.status) }
            Section {
                backupSwitch
                if isConfigured {
                    configured
                } else if hasRecoveryKey {
                    recoveryKeyRow
                }
                if unreadableCount > 0 {
                    Button("Delete Unreadable Clips\u{2026}", role: .destructive) { confirmsDeletingUnreadable = true }
                        .accessibilityIdentifier(AccessibilityID.deleteUnreadableClipsButton)
                }
                if hasRecoveryKey, let explanation = appState.authenticationAvailability.explanation {
                    Text(explanation).pestoCaption()
                }
            } header: {
                Text("Backup").settingsRow("Backup")
            } footer: {
                if sync == nil { Text(footerText).pestoCaption() }
            }
            if let sync {
                let showsTable = isConfigured || sync.isEnabled
                Section {
                    SyncRows(controller: sync, sharesBackupFolder: sharesBackupFolder, backupIsOn: isConfigured)
                } header: {
                    Text("Sync")
                } footer: {
                    if !showsTable { Text(footerText).pestoCaption() }
                }
                if showsTable { Section { contentsTable } footer: { Text(footerText).pestoCaption() } }
            } else if isConfigured {
                Section { contentsTable }
            }
        }
        .syncSheets(sync)
        .onChange(of: appState.isHistoryLocked) { _, locked in if locked { closeKeySheet() } }
        .onChange(of: appState.pendingRestoreFile, initial: true) { takeOpenedFile() }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { now = $0 }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            let nowPaused = settings.pausedAfterClear
            if paused != nowPaused { paused = nowPaused }
            let nowConfigured = settings.isEnabled
            if isConfigured != nowConfigured { isConfigured = nowConfigured }
            if problem != settings.problem { problem = settings.problem }
            if lastBackup != settings.lastBackup { lastBackup = settings.lastBackup }
        }
        .confirmationDialog(
            "Turn off backup on this Mac?", isPresented: $confirmsTurningOff, titleVisibility: .visible
        ) {
            Button("Turn Off Backup", role: .destructive) { Task { await removeBackup() } }
        } message: {
            Text(
                "The file stays in its folder; delete it in Finder if you no longer want it. " +
                    "Your other Macs\u{2019} files are never changed."
            )
        }
        .confirmationDialog(
            "Delete the clips that cannot be opened?", isPresented: $confirmsDeletingUnreadable,
            titleVisibility: .visible
        ) {
            Button("Delete Clips", role: .destructive) { Task { await deleteUnreadableClips() } }
        } message: {
            Text(
                "They cannot be pasted or backed up. A backup made earlier can still bring a readable copy back."
            )
        }
        .confirmationDialog(
            "Replace the backup with the current history?", isPresented: $confirmsReplacement, titleVisibility: .visible
        ) {
            Button("Replace Backup", role: .destructive) { Task { await backUpNow(allowShrink: true) } }
        } message: {
            Text(
                "The backup in the folder holds more than your history does now. " +
                    "The old file is kept as a previous copy."
            )
        }
        .sheet(item: $sheet, onDismiss: takeOpenedFile) { which in
            switch which {
            case .setUp:
                AutoBackupSheet(container: modelContext.container) {
                    sheet = nil
                    refreshState()
                }
            case let .restore(file):
                RestoreSheet(
                    coordinator: BackupCoordinator(container: modelContext.container), onClose: { sheet = nil },
                    openedFile: file
                )
            case let .recoveryKey(key):
                RecoveryKeySheet(key: key) { sheet = nil }
            }
        }
    }

    private var footerText: String {
        if !isConfigured {
            return DataCardCopy.closingNote
        }
        return "To use these clips on another Mac, restore the file there. Restoring adds to that Mac; it never " +
            "replaces its clips."
    }

    private var backupStatus: BackupStatus {
        BackupStatus(isEnabled: isConfigured, pausedAfterClear: paused)
    }

    private var chip: BackupChip {
        BackupChip(status: backupStatus, lastBackup: lastBackup, problem: problem)
    }

    private var backupSwitch: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Toggle("Back up this Mac", isOn: Binding(
                    get: { isConfigured },
                    set: { on in
                        if on { show(.setUp) } else { confirmsTurningOff = true }
                    }
                ))
                .accessibilityIdentifier(AccessibilityID.backupSwitch)
                InfoPopoverButton(
                    "About backup",
                    verbatimMessage: DataCardCopy.backupSentence(isConfigured: isConfigured)
                )
                Spacer()
                if !isConfigured {
                    Button("Set Up Backup\u{2026}") { show(.setUp) }
                        .buttonStyle(.pestoProminent)
                        .controlSize(.small)
                        .accessibilityIdentifier(AccessibilityID.setUpBackupButton)
                    Button("Restore from Backup\u{2026}") { show(.restore(nil)) }
                        .controlSize(.small)
                        .accessibilityIdentifier(AccessibilityID.restoreBackupButton)
                }
            }
            if isConfigured {
                BackupStatusLine(
                    chip: chip, lastBytes: settings.lastBytes, lastMessage: status, pulse: pulse,
                    automatic: automatic, deleteFailed: settings.deleteFailed, nextText: nextText
                )
            } else {
                Text("One encrypted file of your clips, collections, snippets, and settings.")
                    .pestoCaption()
            }
        }
    }

    private var sync: SyncController? {
        appState.syncController
    }

    private var sharesBackupFolder: Bool {
        guard isConfigured, let backupFolder = settings.folder?.standardizedFileURL,
              let sync, sync.isEnabled else { return false }
        return sync.folderURL.deletingLastPathComponent().standardizedFileURL == backupFolder
    }

    private var contentsTable: some View {
        BackupContentsTable(
            backupOn: isConfigured,
            backupSecrets: Binding(
                get: { includesSecrets },
                set: { on in Task { await setIncludesSecrets(on) } }
            ),
            syncOn: sync?.isEnabled == true,
            syncSecrets: sync.map { controller in
                Binding(
                    get: { controller.includesSecrets },
                    set: { on in Task { await setSyncIncludesSecrets(on, controller) } }
                )
            },
            keepsHere: sync?.keepsHere ?? 0
        )
    }

    private var recoveryKeyRow: some View {
        Button("Show Recovery Key\u{2026}") { Task { await showRecoveryKey() } }
            .disabled(appState.authenticationAvailability == .unavailable)
            .accessibilityIdentifier(AccessibilityID.showRecoveryKeyButton)
    }

    @ViewBuilder
    private var configured: some View {
        if let folder = settings.folder {
            HStack(spacing: 8) {
                Text("Where your copies live")
                Spacer(minLength: 12)
                Text(SyncFolderLocation.displayName(for: folder))
                    .pestoQuiet()
                    .lineLimit(1)
                    .truncationMode(.middle)
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                Button("Change\u{2026}", action: changeFolder)
                    .disabled(working)
                    .accessibilityIdentifier(AccessibilityID.backupChangeFolderButton)
            }
        }
        HStack(spacing: 8) {
            Text("Protected by")
            Spacer(minLength: 12)
            if let protection = settings.protection {
                Text(protection == .recoveryKey ? "Recovery key" : "Passphrase").pestoQuiet()
            }
            recoveryKeyRow
        }
        if settings.lastSkippedLarge > 0 {
            Text("\(settings.lastSkippedLarge) clips over 10 MB, such as large pictures, are left out.")
                .pestoCaption()
        }
        HStack(spacing: 8) {
            if case .paused = chip {
                Button("Resume Backup\u{2026}") { confirmsReplacement = true }
                    .accessibilityIdentifier(AccessibilityID.resumeBackupButton)
            } else if chip == .needsYou(.keyClosed) {
                Button("Resume Backup\u{2026}") { Task { await backUpNow() } }
                    .disabled(working)
                    .accessibilityIdentifier(AccessibilityID.resumeBackupButton)
            } else {
                Button("Back Up Now") { Task { await backUpNow() } }
                    .disabled(working)
                    .accessibilityIdentifier(AccessibilityID.autoBackupNowButton)
            }
            Button("Restore from Backup\u{2026}") { show(.restore(nil)) }
                .accessibilityIdentifier(AccessibilityID.restoreBackupButton)
            Spacer()
            Button("Remove Backup\u{2026}", role: .destructive) { confirmsTurningOff = true }
        }
    }

    private var nextText: String? {
        _ = now
        guard let next = AutoBackupHolder.service?.nextBackup else { return nil }
        return "Next backup around \(next.formatted(date: .omitted, time: .shortened))."
    }

    /// A key exists once any backup has been written (each one raises the sequence), or a backup is set up. Asking the
    /// Keychain instead would prompt for a password just for opening this pane on a build the item does not know.
    private static func storedKeyExists() -> Bool {
        AutoBackupSettings().isEnabled || AppDefaults.store.integer(forKey: BackupCoordinator.sequenceKey) > 0
    }

    private func refreshState() {
        paused = settings.pausedAfterClear
        isConfigured = settings.isEnabled
        automatic = settings.runsAutomatically
        includesSecrets = settings.includesSecrets
        problem = settings.problem
        lastBackup = settings.lastBackup
        hasRecoveryKey = Self.storedKeyExists()
    }

    private func setIncludesSecrets(_ on: Bool) async {
        guard await ProtectedAction.permitted(reason: "Change what your Pesto backup includes") else { return }
        settings.includesSecrets = on
        includesSecrets = on
        AutoBackupHolder.service?.noteChange()
    }

    private func setSyncIncludesSecrets(_ on: Bool, _ controller: SyncController) async {
        guard await ProtectedAction.permitted(reason: "Change what Pesto syncs") else { return }
        await controller.setIncludesSecrets(on)
    }

    /// The set-up and restore sheets close themselves, each at the step that may not stay on screen behind the lock.
    private func closeKeySheet() {
        if case .recoveryKey = sheet { sheet = nil }
    }

    /// Taken before the question, so an answer that comes after the pane is gone cannot leave it for a later visit. A
    /// file that arrives over another sheet or during the question waits for it to end.
    private func takeOpenedFile() {
        guard sheet == nil, !isAsking, let file = appState.pendingRestoreFile else { return }
        appState.pendingRestoreFile = nil
        show(.restore(file))
    }

    private func show(_ which: ActiveSheet) {
        guard !isAsking else { return }
        isAsking = true
        Task {
            defer { isAsking = false }
            guard await appState.unlockHistoryIfNeeded(),
                  await ProtectedAction.permitted(reason: "Set up, restore or run your Pesto backup") else
            {
                appState.pendingRestoreFile = nil
                return
            }
            sheet = which
        }
    }

    private func showRecoveryKey() async {
        guard await HistoryLockPolicy.permitsSensitiveAction(
            using: UserAuthenticator.current, reason: "Show the recovery key for your Pesto backups",
            requireFresh: true
        ) else { return }
        guard await appState.openKeys(.backup(), for: .backup),
              let key = try? BackupKeyStore().existingKey() else { return }
        appState.noteFreshAuthentication()
        sheet = .recoveryKey(key.recoveryKey)
    }

    private func removeBackup() async {
        guard await ProtectedAction.permitted(reason: String(localized: "Turn off your Pesto backup")) else { return }
        AutoBackupHolder.service?.disable()
        settings.turnOff()
        refreshState()
        status = "Backup is off. The file stays in its folder; delete it in Finder if you no longer want it."
    }

    private func backUpNow(allowShrink: Bool = false) async {
        guard await ProtectedAction.permitted(reason: "Back up your clipboard history"),
              await appState.openKeys(.backup(), for: .backup) else { return }
        working = true
        defer { working = false }
        let service = AutoBackupHolder.service ?? AutoBackupService(container: modelContext.container)
        AutoBackupHolder.service = service
        await report(service.backUpNow(allowShrink: allowShrink), written: "Backed up.")
        refreshState()
    }

    private func report(_ outcome: AutoBackupService.Outcome, written: String) {
        switch outcome {
        case .written:
            status = written
            pulse += 1
        case .needsSetup: status = "Turn the backup off and set it up again."
        case .folderUnavailable:
            status = "The folder is not available. Is the drive or iCloud Drive connected? You can choose another."
        case .failed: status = "The backup could not be written."
        case .keyClosed: status = nil
        case let .refused(refusal):
            status = BackupMessages.text(for: refusal)
            if refusal.needsConfirmation { confirmsReplacement = true }
            if case let .unreadableClips(count) = refusal { unreadableCount = count }
        }
    }

    private func changeFolder() {
        Task {
            guard await ProtectedAction.permitted(reason: "Move your Pesto backup to another folder"),
                  await appState.openKeys(.backup(), for: .backup) else { return }
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.prompt = "Choose"
            panel.message = "Choose the folder for the backup file"
            guard panel.runModal() == .OK, let folder = panel.url,
                  await ProtectedAction.permitted(reason: "Move your Pesto backup to another folder") else { return }
            working = true
            defer { working = false }
            let service = AutoBackupHolder.service ?? AutoBackupService(container: modelContext.container)
            AutoBackupHolder.service = service
            await report(
                service.changeFolder(to: folder),
                written: "Backup moved. The old file stays in its folder; delete it in Finder if you no longer want it."
            )
            refreshState()
        }
    }

    private func deleteUnreadableClips() async {
        guard await ProtectedAction.permitted(reason: "Delete the clips that cannot be opened"),
              let service = AutoBackupHolder.service else { return }
        let removed = await service.deleteUnreadableClips()
        unreadableCount = 0
        status = String(localized: "Deleted \(removed) clips that could not be opened.")
        await backUpNow()
    }
}

private extension AutoBackupRefusal {
    var needsConfirmation: Bool {
        switch self {
        case .muchSmaller, .keptAfterClear: true
        case .storeNotOnDisk, .unreadableClips, .anotherKeyInFolder: false
        }
    }
}

enum BackupMessages {
    static func waiting(automatic: Bool) -> String {
        automatic
            ? String(localized: "No backup has been written yet. It updates by itself after you copy.")
            : String(localized: "No backup has been written yet. Choose Back Up Now to write one.")
    }

    static func paused(deleteFailed: Bool) -> String {
        deleteFailed
            ? String(localized: "The old backup could not be deleted. Automatic backup waits until you choose.")
            : String(localized: """
            You cleared everything and kept the backup, so it still holds your old clips. \
            Automatic backup waits until you choose.
            """)
    }

    static func text(for refusal: AutoBackupRefusal) -> String {
        switch refusal {
        case .storeNotOnDisk:
            "Pesto could not open your saved history, so this session is not saved. The backup was left as it is."
        case let .unreadableClips(count):
            String(localized: "\(count) clips cannot be opened, so the backup was left as it is.")
        case .muchSmaller:
            "Your history is much smaller than the last backup, so the backup was left as it is."
        case .keptAfterClear:
            "You cleared your history, so the backup from before was left as it is."
        case .anotherKeyInFolder:
            "The folder holds a backup this Mac\u{2019}s key does not open, so it was left as it is. " +
                "Restore from it, choose another folder, or delete the file."
        }
    }

    static func text(for error: any Error) -> String {
        if error as? AutoBackupError == .backupAlreadyInFolder {
            return "That folder already holds a Pesto backup this Mac cannot open. " +
                "Restore from it first, choose another folder, or delete the file."
        }
        return switch error as? BackupError {
        case .wrongCredential: "That passphrase or recovery key does not open this backup."
        case .notABackup: "That file is not a Pesto backup."
        case .unsupportedVersion: "This backup was made by a newer Pesto. Update Pesto to open it."
        case .corrupted: "This file is damaged or has been changed, so Pesto will not use it."
        case .malformedRecoveryKey: "That recovery key is not valid. Check it for a typo."
        case nil: "Couldn’t open the backup. Try another file or try again."
        }
    }

    static func size(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
