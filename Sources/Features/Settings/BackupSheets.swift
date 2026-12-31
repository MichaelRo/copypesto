// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI
import UniformTypeIdentifiers

/// Shown once, when a backup key is first made. Copying uses the concealed marker, so Pesto's own watcher does not save
/// the key into the history it protects.
struct RecoveryKeyNotice: View {
    let key: String
    @Binding var stored: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your recovery key").font(.headline)
            Text(key).font(.system(.body, design: .monospaced)).textSelection(.enabled)
            Text(
                "It opens this backup and every later one if you forget your passphrase, or have none. Keep it " +
                    "somewhere safe, apart from the backup, such as your password manager. You can show it again " +
                    "in Settings, Data, behind Touch ID or your password."
            )
            .pestoCaption()
            RecoveryKeyActions(key: key)
            Toggle("I have stored my recovery key", isOn: $stored)
                .pestoCheckboxToggleStyle()
        }
    }
}

/// Copy, or save as a text file, a recovery key. The copy is marked concealed so Pesto itself and other clipboard
/// managers do not keep it in history, and it leaves the clipboard after a while unless something else was copied.
struct RecoveryKeyActions: View {
    let key: String
    @Environment(AppState.self) private var appState: AppState
    @State private var message: String?

    var body: some View {
        HStack {
            Button("Copy Recovery Key", action: copy)
            Button("Save as File\u{2026}", action: save)
            if let message { Text(message).pestoCaption() }
        }
    }

    private func copy() {
        appState.copyRecoveryKey(key)
        message = "Copied. It clears soon."
    }

    private func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Pesto recovery key.txt"
        panel.allowedContentTypes = [.plainText]
        panel.message = "Save the recovery key somewhere safe, apart from your backups"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = "Pesto recovery key\n\n\(key)\n\nThis key opens your Pesto backups. Keep this file private " +
            "and apart from the backups.\n"
        let saved = FileManager.default.createFile(
            atPath: url.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]
        )
        message = saved ? "Saved." : "Couldn’t save the file. Choose another folder."
    }
}

/// Shows the key again, for the person who did not keep it the first time. Opened only after Touch ID or the account
/// password.
struct RecoveryKeySheet: View {
    let key: String
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your recovery key").font(.title3.weight(.semibold))
            Text(key).font(.system(.body, design: .monospaced)).textSelection(.enabled)
            Text(
                "Anyone with this key and a backup file can read your clips. Keep it in your password manager, " +
                    "apart from the backups."
            )
            .pestoCaption()
            RecoveryKeyActions(key: key)
            HStack {
                Spacer()
                Button("Done", action: onClose).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}

/// What happened to the settings in a restored backup, and the changes that were held back for the person to approve.
struct RestoreSettingsOutcome: Equatable {
    var note: String
    var heldBack: [SettingsBackupManager.HeldBack] = []
    var data: Data?
}

struct RestoreSheet: View {
    private enum Phase {
        case choose
        case working
        case preview(BackupPreview)
        case done(BackupRestoreSummary, settings: RestoreSettingsOutcome?)
        case failed(String)
    }

    private enum CredentialKind: String, CaseIterable {
        case passphrase = "Passphrase"
        case recoveryKey = "Recovery key"
    }

    let coordinator: BackupCoordinator
    let onClose: () -> Void
    @Environment(AppState.self) private var appState: AppState
    /// Set when the history cannot be opened: the restore discards it first, after the backup has been verified.
    var replacing: (@MainActor () throws -> Void)?
    /// False in the lost-key window, whose title bar already says it.
    var showsHeading = true
    var openedFile: URL?
    @State private var file: URL?
    @State private var takenFile: URL?
    @State private var kind = AutoBackupSettings().protection == .recoveryKey
        ? CredentialKind.recoveryKey : .passphrase
    @State private var secret = ""
    @FocusState private var secretIsFocused: Bool
    @State private var phase = Phase.choose
    @State private var restoresSettings = true
    @State private var counts: BackupRestorePreview?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showsHeading {
                Text("Restore from Backup").font(.title3.weight(.semibold))
            }
            Group {
                switch phase {
                case .choose: choose
                case .working: SheetWorkingIndicator()
                case let .preview(found): previewView(found)
                case let .done(summary, settings): done(summary, settings: settings)
                case let .failed(message): failure(message)
                }
            }
            .transition(.opacity)
        }
        .animation(Motion.animation(.pestoQuick), value: step)
        .padding(20)
        .frame(width: 440)
        .onChange(of: appState.isHistoryLocked) { _, locked in if locked { closeForLock() } }
        .onAppear { if file == nil { file = openedFile } }
        .onChange(of: appState.pendingRestoreFile, initial: true) { takeOpenedFile() }
        .onChange(of: step) { if step != .failed { takeOpenedFile() } }
        .onChange(of: SecretField(file: file, kind: kind, step: step), initial: true) {
            if file != nil, step == .choose { secretIsFocused = true }
        }
    }

    private struct SecretField: Equatable {
        let file: URL?
        let kind: CredentialKind
        let step: RestoreStep
    }

    /// In the lost-key window the file stays with the app until it is restored: closing the window leads back to the
    /// alert, and from there to this window again or to an empty history that may still take it.
    private func takeOpenedFile() {
        guard step.takesOpenedFile, let opened = appState.pendingRestoreFile else { return }
        if replacing == nil {
            appState.pendingRestoreFile = nil
        } else {
            guard opened != takenFile else { return }
            takenFile = opened
        }
        file = opened
        phase = .choose
    }

    /// The lost-key window has no history to lock. A restore under way goes on: it was allowed when it began.
    private func closeForLock() {
        guard replacing == nil else { return }
        secret = ""
        if case .working = phase { return }
        onClose()
    }

    private func permits() async -> Bool {
        if replacing != nil { return true }
        return await appState.permitsFromOpenSheet(reason: String(localized: "Restore your Pesto backup"))
    }

    private var canOpen: Bool {
        file != nil && !secret.isEmpty
    }

    /// Which step is showing, so a change of step fades instead of jumping.
    private var step: RestoreStep {
        switch phase {
        case .choose: .choose
        case .working: .working
        case .preview: .preview
        case .done: .done
        case .failed: .failed
        }
    }

    private var choose: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("Choose Backup\u{2026}", action: chooseFile)
                Text(file?.lastPathComponent ?? "No file chosen").pestoQuiet().lineLimit(1)
            }
            Picker("Open with", selection: $kind) {
                ForEach(CredentialKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            if kind == .passphrase {
                SecureField("Passphrase", text: $secret).focused($secretIsFocused).onSubmit(open)
            } else {
                TextField("Recovery key", text: $secret).font(.system(.body, design: .monospaced))
                    .focused($secretIsFocused).onSubmit(open)
            }
            Text("Nothing is changed until you have seen what the backup holds and confirmed.")
                .pestoCaption()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onClose).keyboardShortcut(.cancelAction)
                Button("Open", action: open).keyboardShortcut(.defaultAction).disabled(!canOpen)
            }
        }
    }

    private func previewView(_ preview: BackupPreview) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(contents(of: preview)), saved \(saved(preview)).")
            if let counts { countsView(counts) }
            if replacing != nil {
                Text("Your current history cannot be opened on this Mac. Restoring replaces it with this backup.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(
                    "Clips you already have are skipped and nothing is reordered. " +
                        "A clip you deleted is not brought back."
                )
                .pestoCaption()
            }
            if preview.settingsData != nil {
                Toggle("Restore settings too", isOn: $restoresSettings)
                    .pestoCheckboxToggleStyle()
                    .accessibilityIdentifier(AccessibilityID.restoreSettingsToggle)
                Text(
                    "Settings that would delete history or keep less of it stay as they are on this Mac. " +
                        "The history lock, the screen-sharing blur and the excluded apps are never restored."
                )
                .pestoCaption()
            }
            if preview.warning == .olderThanThisMac {
                Label(
                    "This backup is older than the last one made on this Mac. Restoring adds its clips and "
                        + "collections to your history; check it is the one you mean.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.callout).foregroundStyle(Color.statusWarning)
            }
            HStack {
                if preview.settingsData != nil, replacing == nil {
                    Button("Restore Settings Only") { restoreSettingsOnly(preview) }
                }
                Spacer()
                Button("Cancel", role: .cancel, action: onClose).keyboardShortcut(.cancelAction)
                Button("Restore") { restore(preview) }.keyboardShortcut(.defaultAction)
            }
        }
    }

    private func countsView(_ counts: BackupRestorePreview) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: restoreCountsHeadline(counts))
            if counts.deletedHere > 0 {
                Text("\(CountText.clips(counts.deletedHere)) you deleted stay deleted.").pestoCaption()
            }
            if counts.wouldRemove > 0 {
                let removed = CountText.clips(counts.wouldRemove)
                Text("\(removed) here were deleted where this backup was made, and would be removed.").pestoCaption()
            }
        }
        .accessibilityIdentifier(AccessibilityID.restoreCounts)
    }

    private func restoreCountsHeadline(_ counts: BackupRestorePreview) -> String {
        let already = counts.alreadyHere > 0 ? CountText.alreadyHere(counts.alreadyHere) : nil
        let lead = if counts.wouldAdd == 0, counts.newCollections == 0 {
            String(localized: "No new clips to add.")
        } else if counts.wouldAdd == 0 {
            String(localized: "\(CountText.collections(counts.newCollections)) would be added.")
        } else {
            String(localized: "Up to \(added(counts)) would be added.")
        }
        return [lead, already].compactMap(\.self).joined(separator: " ")
    }

    private func added(_ counts: BackupRestorePreview) -> String {
        guard counts.newCollections > 0 else { return CountText.clips(counts.wouldAdd) }
        return CountText.list([CountText.clips(counts.wouldAdd), CountText.collections(counts.newCollections)])
    }

    private func contents(of preview: BackupPreview) -> String {
        CountText.list([
            CountText.clips(preview.itemCount), CountText.collections(preview.collectionCount),
            CountText.deletions(preview.deletionCount)
        ])
    }

    private func restoredWords(_ summary: BackupRestoreSummary) -> String {
        CountText.list([CountText.clips(summary.restored), CountText.collections(summary.collections)])
    }

    private func saved(_ preview: BackupPreview) -> String {
        preview.createdAt.formatted(date: .abbreviated, time: .shortened)
    }

    private func done(_ summary: BackupRestoreSummary, settings: RestoreSettingsOutcome?) -> some View {
        let already = summary.alreadyHad > 0 ? " \(CountText.alreadyHere(summary.alreadyHad))" : ""
        return VStack(alignment: .leading, spacing: 12) {
            if summary.restored > 0 || summary.collections > 0 {
                Text("Restored \(restoredWords(summary)).\(already)")
            } else if summary.alreadyHad > 0 || settings == nil {
                Text("Nothing new to restore.\(already)")
            }
            if let settings {
                Text(settings.note).pestoCaption()
                if !settings.heldBack.isEmpty {
                    HeldBackView(summary: summary, settings: settings, onApply: applyHeldBack)
                }
            }
            if summary.failed > 0 {
                Text("\(CountText.clips(summary.failed)) could not be restored.").foregroundStyle(Color.statusWarning)
            }
            HStack {
                Spacer()
                Button("Done", action: onClose).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func applyHeldBack(_ summary: BackupRestoreSummary, _ settings: RestoreSettingsOutcome) {
        Task {
            guard await permits(), let outcome = Self.applyHeldBackSettings(settings) else { return }
            phase = .done(summary, settings: outcome)
        }
    }

    static func applyHeldBackSettings(
        _ settings: RestoreSettingsOutcome,
        into defaults: UserDefaults = AppDefaults.store
    )
    -> RestoreSettingsOutcome? {
        guard let data = settings.data else { return nil }
        let note = if (try? SettingsBackupManager.restore(
            from: data, approving: Set(settings.heldBack.map(\.key)), into: defaults
        )) != nil {
            String(localized: "Settings restored.")
        } else {
            String(localized: "The settings in the backup could not be read, so they were left as they are.")
        }
        return RestoreSettingsOutcome(note: note)
    }

    private func failure(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(message)
            HStack {
                Spacer()
                Button("Back") { phase = .choose }
                Button("Close", action: onClose)
            }
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [BackupFileType.utType, .data]
        panel.allowsMultipleSelection = false
        let configuration = RuntimeConfiguration.current
        #if DEBUG
        if configuration.mode == .uiTest,
           let path = ProcessInfo.processInfo.environment["PESTO_UITEST_BACKUP_FILE"],
           !path.isEmpty
        {
            file = URL(fileURLWithPath: path)
            return
        }
        #endif
        if configuration.mode == .uiTest, configuration.keyLossFixture {
            // A UI test cannot drive the file panel: the lost-key flow's fixture backup stands in for the choice.
            file = AppPaths.supportDirectory.appendingPathComponent(KeyLossFixture.fileName)
            return
        }
        if panel.runModal() == .OK { file = panel.url }
    }

    private func open() {
        guard let file, canOpen else { return }
        if case .choose = phase {} else { return }
        phase = .working
        Task {
            do {
                let credential: BackupCredential = try kind == .passphrase
                    ? .passphrase(secret) : .recoveryKey(BackupKey(recoveryKey: secret))
                let found = try await coordinator.open(file, credential: credential)
                counts = replacing == nil ? try? await coordinator.restorePreview(found) : nil
                phase = .preview(found)
            } catch {
                phase = .failed(BackupMessages.text(for: error))
            }
        }
    }

    /// What to tell the person about the settings, or nil when there is nothing to say.
    private func restoreSettingsIfAsked(from preview: BackupPreview) -> RestoreSettingsOutcome? {
        guard restoresSettings else { return nil }
        return Self.restoreSettings(from: preview.settingsData)
    }

    static func restoreSettings(
        from data: Data?,
        into defaults: UserDefaults = AppDefaults.store
    )
    -> RestoreSettingsOutcome? {
        guard let data else { return nil }
        guard let result = try? SettingsBackupManager.restore(from: data, into: defaults) else {
            return RestoreSettingsOutcome(
                note: String(localized: "The settings in the backup could not be read, so they were left as they are.")
            )
        }
        guard !result.heldBack.isEmpty else {
            return RestoreSettingsOutcome(note: String(localized: "Settings restored."))
        }
        let held = result.heldBack.count
        return RestoreSettingsOutcome(
            note: String(localized: "Settings restored, except \(held) that would delete history or keep less of it."),
            heldBack: result.heldBack, data: data
        )
    }

    private func restoreSettingsOnly(_ preview: BackupPreview) {
        phase = .working
        Task {
            guard await permits() else {
                if appState.isHistoryLocked { onClose() } else { phase = .preview(preview) }
                return
            }
            let outcome = Self.restoreSettings(from: preview.settingsData) ?? RestoreSettingsOutcome(
                note: String(localized: "The settings in the backup could not be read, so they were left as they are.")
            )
            phase = .done(BackupRestoreSummary(), settings: outcome)
        }
    }

    private func restore(_ preview: BackupPreview) {
        phase = .working
        Task {
            guard await permits() else {
                if appState.isHistoryLocked { onClose() } else { phase = .preview(preview) }
                return
            }
            do {
                let summary = if let replacing {
                    try await coordinator.restore(preview, replacing: {
                        try replacing()
                        if appState.pendingRestoreFile == takenFile { appState.pendingRestoreFile = nil }
                    })
                } else {
                    try await coordinator.restore(preview)
                }
                appState.clearShelfSuggestions()
                appState.startSimilarityWork(forceReload: true)
                phase = .done(summary, settings: restoreSettingsIfAsked(from: preview))
            } catch {
                phase = .failed(ErrorSentence.joined(String(localized: "Couldn\u{2019}t restore."), error))
            }
        }
    }

    struct HeldBackView: View {
        let summary: BackupRestoreSummary
        let settings: RestoreSettingsOutcome
        var onApply: ((BackupRestoreSummary, RestoreSettingsOutcome) -> Void)?

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text("The backup also asks Pesto to delete history or keep less of it:").font(.callout)
                ForEach(settings.heldBack, id: \.key) { held in
                    Text("\u{2022} \(held.description)").pestoCaption()
                }
                Button("Apply These Too") { onApply?(summary, settings) }
                    .accessibilityIdentifier(AccessibilityID.applyHeldBackSettings)
            }
        }
    }
}
