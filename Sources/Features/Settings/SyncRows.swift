// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The Sync half of the Backup and Sync group: the switch with what it is not, the real state, where the copies live,
/// where the key lives, the devices this Mac verified (read-only, ADR 0017), adding a device by a pairing code, and
/// Reset Sync and Leave Sync.
struct SyncRows: View {
    let controller: SyncController
    var sharesBackupFolder = false
    var backupIsOn = false
    @Environment(AppState.self) private var appState: AppState
    @State private var confirmsReset = false
    @State private var confirmsLeave = false

    var body: some View {
        Group {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Toggle("Sync with my other devices", isOn: Binding(
                        get: { controller.isEnabled },
                        set: { on in if on { setUp() } else { controller.pause() } }
                    ))
                    .accessibilityIdentifier(AccessibilityID.syncSwitch)
                    .settingsRow("Sync with my other devices")
                    Spacer()
                    if !controller.isEnabled {
                        Button("Set Up Sync\u{2026}", action: setUp)
                            .buttonStyle(.pestoProminent)
                            .controlSize(.small)
                            .accessibilityIdentifier(AccessibilityID.syncSetUpButton)
                    }
                }
                warning
                Link(destination: CompanionApps.iPhoneAppStore) {
                    Label("Get Pesto for iPhone and iPad", systemImage: "iphone")
                }
                .buttonStyle(.pestoLink)
                .font(.caption)
                .padding(.leading, 24)
                .accessibilityIdentifier(AccessibilityID.syncCompanionLink)
                if controller.isEnabled { statusLine }
            }
            if controller.isEnabled { details }
        }
        .confirmationDialog("Reset Sync?", isPresented: $confirmsReset, titleVisibility: .visible) {
            Button("Reset Sync", role: .destructive) { afterUnlock { Task { await controller.reset() } } }
        } message: {
            Text(verbatim: SyncCopy.resetMessage(controller.keyMode))
        }
        .confirmationDialog("Leave Sync on this Mac?", isPresented: $confirmsLeave, titleVisibility: .visible) {
            Button("Leave Sync", role: .destructive) { afterUnlock { controller.leave() } }
        } message: {
            Text(
                "This Mac stops syncing and removes its own files from the folder. " +
                    "Your other devices keep everything. Clips already on this Mac stay."
            )
        }
    }

    private var showsNoBackupNote: Bool {
        DataCardCopy.showsNoBackupNote(syncOn: controller.isEnabled, backupOn: backupIsOn)
    }

    private var warning: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(showsNoBackupNote ? Color.statusBad : Color.primary)
                    .accessibilityHidden(true)
                Text(DataCardCopy.syncLead).font(.callout.weight(.semibold))
            }
            Text(DataCardCopy.syncCaption).pestoCaption().padding(.leading, 24)
            if showsNoBackupNote {
                Text(DataCardCopy.noBackupNote).pestoCaption().padding(.leading, 24)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var statusLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(controller.status.dotColor).frame(width: 8, height: 8).accessibilityHidden(true)
            Text("\(controller.status.title). \(statusDetail)").font(.callout)
        }
        .padding(.top, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(AccessibilityID.syncStatus)
    }

    private var statusDetail: String {
        controller.needsFolder
            ? SyncCopy.chooseFolderFirst : controller.status.detail(inICloudDrive: controller.usesICloudDrive)
    }

    @ViewBuilder
    private var details: some View {
        if controller.needsFolder { missingFolder } else { runningDetails }
    }

    private var missingFolder: some View {
        HStack(spacing: 8) {
            Button("Choose Folder\u{2026}") { afterUnlock { Task { await changeFolder() } } }
                .accessibilityIdentifier(AccessibilityID.syncChooseFolderButton)
            Spacer()
            Button("Turn Off Sync") { controller.pause() }.accessibilityIdentifier(AccessibilityID.syncPauseButton)
        }
    }

    @ViewBuilder
    private var runningDetails: some View {
        if !sharesBackupFolder {
            HStack(spacing: 8) {
                Text("Where your copies live")
                Spacer(minLength: 12)
                Text(SyncFolderLocation.displayName(for: controller.folderURL))
                    .pestoQuiet()
                    .lineLimit(1)
                    .truncationMode(.middle)
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([controller.folderURL]) }
                Button("Change\u{2026}") { Task { await changeFolder() } }
                    .accessibilityIdentifier(AccessibilityID.syncChangeFolderButton)
            }
        }
        if !controller.devices.isEmpty { SyncDeviceRows(devices: controller.devices) }
        if controller.status == .needsKey {
            HStack(spacing: 8) {
                Button("Enter Recovery Key\u{2026}") { afterUnlock { controller.beginRecoveryKeyEntry() } }
                    .accessibilityIdentifier(AccessibilityID.syncEnterRecoveryKeyButton)
                Button("Ask Another Device\u{2026}") { afterUnlock { controller.askAnotherMac() } }
                    .accessibilityIdentifier(AccessibilityID.syncAskAnotherMacButton)
                Button("Show Pairing Code\u{2026}") { afterUnlock { controller.showPairingCode() } }
                    .accessibilityIdentifier(AccessibilityID.syncShowPairingCodeButton)
            }
        } else if controller.status == .keyClosed {
            EmptyView()
        } else {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add a device")
                    Text("Scan the code with Pesto on your iPhone or iPad.").pestoCaption()
                }
                Spacer(minLength: 12)
                Button("Show Pairing Code\u{2026}") { afterUnlock { controller.showPairingCode() } }
                    .accessibilityIdentifier(AccessibilityID.syncShowPairingCodeButton)
            }
            .settingsRow("Show Pairing Code")
        }
        if !controller.devices.isEmpty {
            Text(verbatim: SyncDeviceEntry.footer(
                .mac, hasDuplicateName: controller.devices.contains(where: \.sharesName)
            )).pestoCaption()
        }
        if ![.needsKey, .keyClosed].contains(controller.status) {
            HStack(spacing: 8) {
                Text("Sync key")
                Spacer(minLength: 12)
                Text(controller.keyMode == .iCloudKeychain ? "iCloud Keychain" : "This Mac").pestoQuiet()
                Button("Show Recovery Key\u{2026}") { Task { await showRecoveryKey() } }
            }
        }
        switch controller.postQuantumReadiness {
        case .readyToRotate:
            Text("""
            All devices in this sync support stronger encryption. \
            Use Reset Sync\u{2026} to rotate your sync key and remove older pairing grants.
            """)
            .pestoCaption()
        case .waitingForPeers:
            Text("""
            Update your other devices to macOS 26 or iOS and iPadOS 26 or later \
            before upgrading your sync key.
            """)
            .pestoCaption()
        case .notApplicable, .upToDate:
            EmptyView()
        }
        HStack(spacing: 8) {
            if controller.status == .keyClosed {
                Button("Resume Sync\u{2026}", action: resume)
                    .accessibilityIdentifier(AccessibilityID.resumeSyncButton)
            }
            Button("Turn Off Sync") { controller.pause() }.accessibilityIdentifier(AccessibilityID.syncPauseButton)
            Spacer()
            Button("Reset Sync\u{2026}", role: .destructive) { Task { await ask(reset: true) } }
                .accessibilityIdentifier(AccessibilityID.syncResetButton)
            Button("Leave Sync\u{2026}", role: .destructive) { Task { await ask(reset: false) } }
                .accessibilityIdentifier(AccessibilityID.syncLeaveButton)
        }
    }

    /// The sync key opens every synced clip, so a locked history is unlocked before sync is set up or a device added.
    private func afterUnlock(_ action: @escaping () -> Void) {
        Task {
            guard await appState.unlockHistoryIfNeeded() else { return }
            action()
        }
    }

    private func setUp() {
        afterUnlock {
            Task {
                guard await appState.openKeys(controller.keys(), for: .sync) else { return }
                controller.beginSetUp()
            }
        }
    }

    private func resume() {
        afterUnlock {
            Task {
                guard await appState.openKeys(controller.keys(), for: .sync) else { return }
                await controller.resumeWithOpenKeys()
            }
        }
    }

    private func ask(reset: Bool) async {
        guard await appState.unlockHistoryIfNeeded(),
              await ProtectedAction.permitted(reason: "Reset or leave Pesto sync"),
              await appState.openKeys(controller.keys(), for: .sync) else { return }
        if reset { confirmsReset = true } else { confirmsLeave = true }
    }

    private func changeFolder() async {
        guard await ProtectedAction.permitted(reason: "Move Pesto sync to another folder") else { return }
        let near = controller.needsFolder ? nil : controller.folderURL.deletingLastPathComponent()
        guard let folder = SyncFolderPanel.choose(near: near),
              await ProtectedAction.permitted(reason: "Move Pesto sync to another folder"),
              await appState.openKeys(controller.keys(in: folder), for: .sync) else { return }
        controller.changeFolder(to: folder)
    }

    private func showRecoveryKey() async {
        guard await HistoryLockPolicy.permitsSensitiveAction(
            using: UserAuthenticator.current, reason: "Show the recovery key for Pesto sync", requireFresh: true
        ) else { return }
        appState.noteFreshAuthentication()
        controller.presentRecoveryKey()
    }
}

/// Presents whichever sync screen the controller is on, and the request to allow another Mac, as sheets.
struct SyncSheetHost: ViewModifier {
    let controller: SyncController?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(
                get: { controller.map { $0.flow != .idle } ?? false },
                set: { if !$0 { controller?.cancelFlow() } }
            )) {
                if let controller { flowSheet(controller) }
            }
            .sheet(isPresented: Binding(
                get: { controller?.pendingJoin != nil && controller?.flow == .idle },
                set: { _ in }
            )) {
                if let controller, let pending = controller.pendingJoin { SyncApproveSheet(
                    controller: controller,
                    pending: pending
                ) }
            }
            .task(id: controller?.isEnabled) {
                while !Task.isCancelled {
                    controller?.refresh()
                    try? await Task.sleep(for: .seconds(3))
                }
            }
    }

    @ViewBuilder
    private func flowSheet(_ controller: SyncController) -> some View {
        switch controller.flow {
        case .idle: EmptyView()
        case .setUp: SyncSetUpSheet(controller: controller)
        case let .joinOffer(thisMac, group): SyncJoinSheet(controller: controller, thisMac: thisMac, group: group)
        case .iCloudKeychainOff: SyncKeychainOffSheet(controller: controller)
        case .needsKey: SyncNeedsKeySheet(controller: controller)
        case let .chooseApprover(devices): SyncChooseApproverSheet(controller: controller, devices: devices)
        case let .pairing(words, approver): SyncPairingSheet(controller: controller, words: words, approver: approver)
        case .enterRecoveryKey: SyncEnterKeySheet(controller: controller)
        case let .recoveryKey(key): SyncRecoveryKeySheet(controller: controller, key: key)
        case let .failed(message): SyncFailedSheet(controller: controller, message: message)
        case .showingCode, .codeExpired, .codeScannedTwice, .waitingForPeer, .waitingForApproval, .allowScanned:
            codeSheet(controller)
        }
    }

    @ViewBuilder
    private func codeSheet(_ controller: SyncController) -> some View {
        switch controller.flow {
        case let .showingCode(payload, expiresAt):
            SyncShowCodeSheet(controller: controller, payload: payload, expiresAt: expiresAt)
        case .codeExpired: SyncCodeEndedSheet(controller: controller, scannedTwice: false)
        case .codeScannedTwice: SyncCodeEndedSheet(controller: controller, scannedTwice: true)
        // A Mac never scans a code (ADR 0017), so it is never waiting for one or asked about one it scanned.
        default: EmptyView()
        }
    }
}

extension View {
    func syncSheets(_ controller: SyncController?) -> some View {
        modifier(SyncSheetHost(controller: controller))
    }
}
