// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// One choice of Review Your Setup, with its real control. Setup's More options shows the same rows in `.compact`
/// style, with no note (ADR 0012).
struct SetupChoiceRow: View {
    enum Style {
        case compact, listed, worthALook
    }

    let choice: SetupChoice
    var note: SetupNote = .none
    var style: Style = .listed
    var resolved = false
    /// Setup keeps the identifiers its UI tests already use; elsewhere a row is `setupChoice(<choice>)`.
    var identifier: String?
    /// Leaves the review for the place in Settings where this choice lives (shortcut, backup, sync).
    var openInSettings: (SettingsSection, String) -> Void = { _, _ in }

    @Environment(AppState.self) private var appState: AppState
    @Environment(\.pestoAccent) private var accent
    @AppStorage(Setting.keepsRemoteCopies) private var keepsRemoteCopies: Bool
    @AppStorage(Setting.linkPreviews) private var linkPreviews: Bool
    @AppStorage(Setting.retentionDays) private var retentionDays: Int
    @AppStorage(Setting.screenSharingPrivacy) private var screenSharingPrivacy: Bool
    @AppStorage(Setting.biometricLockEnabled) private var historyLock: Bool
    @AppStorage(Setting.autoBackupEnabled) private var backupEnabled: Bool
    @AppStorage(Setting.syncEnabled) private var syncEnabled: Bool
    @State private var checksForUpdates = true
    private let lockMethod = LockMethod.current()

    var body: some View {
        control
            .toggleStyle(.switch)
            .controlSize(style == .listed ? .regular : .small)
    }

    @ViewBuilder
    private var control: some View {
        switch choice {
        case .launchAtLogin: loginRow
        case .linkPreviews: toggle($linkPreviews)
        case .remoteCopies: toggle($keepsRemoteCopies)
        case .screenSharing: toggle($screenSharingPrivacy)
        case .historyLock: lockRow
        case .updateChecks: updatesRow
        case .retention: retentionPicker
        case .openShelf: shelfRow
        case .accessibility: buttonRow(String(localized: "Open System Settings\u{2026}")) {
                AccessibilityPermission.openSystemSettings()
            }
        case .pasteAccess: buttonRow(String(localized: "Open System Settings\u{2026}")) {
                PasteboardAccessSettings.open()
            }
        case .backup: statusRow(status: backupStatus, isOn: backupEnabled) { openInSettings(.data, "Backup") }
        case .sync:
            statusRow(status: syncEnabled ? String(localized: "On") : String(localized: "Off"), isOn: syncEnabled) {
                openInSettings(.data, "Sync with my other devices")
            }
        case .addCopiesOnOpen, .keyboardAndAutoFill, .keyboardSavesAutomatically: EmptyView()
        }
    }

    private var loginRow: some View {
        VStack(alignment: .leading, spacing: 2) {
            LoginItemToggle(title: title)
            text(showsTitle: false)
        }
    }

    private var lockRow: some View {
        toggle(HistoryLockSwitch.binding($historyLock))
            .disabled(appState.authenticationAvailability == .unavailable && !historyLock)
    }

    @ViewBuilder
    private var updatesRow: some View {
        if let updates = appState.automaticUpdateChecks {
            toggle($checksForUpdates)
                .onAppear { checksForUpdates = updates.get() }
                .onChange(of: checksForUpdates) { _, on in updates.set(on) }
        }
    }

    private var shelfRow: some View {
        trailing {
            ShortcutKeycaps(label: shortcutLabel)
            Button(String(localized: "Change\u{2026}")) { openInSettings(.shortcuts, "Open the shelf shortcut") }
        }
    }

    private func buttonRow(_ title: String, action: @escaping () -> Void) -> some View {
        trailing { Button(title, action: action) }
    }

    private func statusRow(status: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        trailing {
            Text(status).pestoCaption()
            Button(isOn ? String(localized: "Open\u{2026}") : String(localized: "Set Up\u{2026}"), action: action)
        }
    }

    private var controlID: String {
        identifier ?? AccessibilityID.setupChoice(choice.rawValue)
    }

    private var title: String {
        SetupChoiceText.title(choice, lockTitle: lockMethod.settingsToggleTitle)
    }

    private var shortcutLabel: String {
        HotkeyDescription.overlay(
            storedKeyCode: AppDefaults.store.value(for: Setting.overlayHotkeyKeyCode),
            storedModifiers: AppDefaults.store.value(for: Setting.overlayHotkeyModifiers)
        )
    }

    private var backupStatus: String {
        guard backupEnabled, let last = AutoBackupSettings().lastBackup else {
            return backupEnabled ? String(localized: "On") : String(localized: "Off")
        }
        return String(localized: "Last backup: \(last.formatted(.relative(presentation: .named)))")
    }

    private var caption: String {
        if style == .worthALook, !SetupChoiceText.shortCaption(choice).isEmpty {
            return SetupChoiceText.shortCaption(choice)
        }
        return SetupChoiceText.caption(choice, shortcut: shortcutLabel)
    }

    private var noteText: String? {
        if resolved { return String(localized: "Turned on.") }
        switch note {
        case .none: return nil
        case .recommendedOn: return String(localized: "Recommended: On")
        case let .evidence(evidence): return SetupChoiceText.evidence(evidence)
        case let .attention(attention): return SetupChoiceText.attention(attention)
        }
    }

    private func text(showsTitle: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if showsTitle {
                Text(title).font(style == .worthALook ? .body.weight(.semibold) : .body)
            }
            if style != .compact || choice == .linkPreviews {
                Text(caption).pestoCaption()
                    .lineLimit(style == .worthALook ? 1 : nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if style != .compact, let noteText {
                noteLine(noteText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func noteLine(_ text: String) -> some View {
        switch (resolved, note) {
        case (false, .evidence), (false, .attention):
            Text(text).font(.caption.weight(.medium))
        default:
            Text(text).font(.caption).pestoQuiet()
        }
    }

    private func toggle(_ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { text() }
            .accessibilityIdentifier(controlID)
    }

    private func trailing(@ViewBuilder _ controls: () -> some View) -> some View {
        HStack(alignment: .center, spacing: 10) {
            text()
            controls().controlSize(.small)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(controlID)
    }

    private var retentionPicker: some View {
        HStack {
            text()
            Picker(title, selection: $retentionDays) {
                ForEach(RetentionChoices.ageDays, id: \.self) { Text(GeneralSettings.ageLabel($0)).tag($0) }
                if !RetentionChoices.isPresetAge(retentionDays) {
                    Text(String(localized: "Custom (\(retentionDays) days)")).tag(retentionDays)
                }
            }
            .labelsHidden()
            .fixedSize()
            .accessibilityIdentifier(controlID)
        }
    }
}
