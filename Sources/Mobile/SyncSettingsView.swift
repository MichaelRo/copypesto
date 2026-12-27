// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UniformTypeIdentifiers

/// Sync on this iPhone or iPad: the real state, the folder, the key, and the devices this one verified (read-only,
/// ADR 0017), and Reset Sync as the one repair.
struct SyncSettingsView: View {
    @Environment(MobileAppState.self) private var appState

    var body: some View {
        Group {
            if let sync = appState.sync {
                SyncSettingsForm(sync: sync)
            } else {
                Form {
                    Text("Sync needs your history, which did not open.").foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Sync")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SyncSettingsForm: View {
    let sync: MobileSync
    @AppStorage(Setting.syncIncludesSecrets) private var includesSecrets: Bool
    @State private var picksFolder = false
    @State private var confirmsReset = false
    @State private var confirmsLeave = false
    @State private var isSyncingNow = false
    @State private var scans = false

    private var device: SyncDeviceKind {
        sync.deviceKind
    }

    var body: some View {
        Form {
            Section {
                SyncStatusRow(status: sync.status)
                if sync.isEnabled {
                    Button {
                        Task {
                            isSyncingNow = true
                            await sync.syncNow()
                            isSyncingNow = false
                        }
                    } label: {
                        HStack {
                            Text("Sync Now")
                            Spacer()
                            if isSyncingNow { ProgressView().controlSize(.small) }
                        }
                    }
                    .disabled(isSyncingNow)
                }
                if sync.status.needsFolder {
                    Button("Choose Folder Again\u{2026}") { picksFolder = true }
                        .accessibilityIdentifier(MobileAccessibilityID.syncChooseFolderButton)
                }
                if !sync.isEnabled {
                    Link(destination: CompanionApps.macDownload) {
                        Label("Get Pesto for Mac", systemImage: "laptopcomputer")
                    }
                    .accessibilityIdentifier(MobileAccessibilityID.syncMacDownloadLink)
                }
            } footer: {
                if !sync.isEnabled { Text(verbatim: SyncCopy.intro(device)) }
            }
            if sync.isEnabled { enabledSections } else { offSections }
        }
        .presentsInSettings(picksFolder || confirmsReset || confirmsLeave || scans)
        .sheet(isPresented: $picksFolder) {
            SyncFolderPicker(
                initialDirectory: BookmarkedSyncFolder.suggestedPickerDirectory(),
                onPicked: { url in
                    picksFolder = false
                    sync.useFolder(url)
                },
                onCancel: { picksFolder = false }
            )
            .ignoresSafeArea()
        }
        .sheet(isPresented: Binding(get: { sync.flow != .idle || scans }, set: { shown in
            if !shown {
                scans = false
                sync.cancelFlow()
            }
        })) {
            SyncFlowSheet(sync: sync, scanning: $scans)
        }
        .sheet(isPresented: Binding(
            get: { sync.pendingJoin != nil && sync.flow == .idle }, set: { _ in }
        )) {
            if let pending = sync.pendingJoin { SyncApproveView(sync: sync, pending: pending) }
        }
        .task(id: "\(sync.isEnabled)-\(sync.flow != .idle)") {
            while !Task.isCancelled {
                sync.refresh()
                try? await Task.sleep(for: .seconds(sync.flow == .idle ? 3 : 1))
            }
        }
    }

    private var offSections: some View {
        Section {
            Button("Turn On Sync\u{2026}") {
                if sync.canBeginSetUp {
                    sync.beginSetUp()
                } else {
                    picksFolder = true
                }
            }
            .accessibilityIdentifier(MobileAccessibilityID.syncTurnOnButton)
            if let name = sync.folderName {
                LabeledContent("Folder", value: name)
                Button("Choose Another Folder\u{2026}") { picksFolder = true }
            }
        } footer: {
            Text(
                "Choose your sync folder (such as iCloud Drive). Clips with secrets stay on this \(device.name) " +
                    "unless you choose."
            )
        }
    }

    @ViewBuilder
    private var enabledSections: some View {
        Section {
            if let name = sync.folderName { LabeledContent("Folder", value: name) }
            Toggle("Also sync clips with secrets", isOn: Binding(
                get: { includesSecrets }, set: { on in Task { await sync.setIncludesSecrets(on) } }
            ))
        }
        if !sync.devices.isEmpty { SyncDevicesSection(devices: sync.devices, thisDevice: device) }
        if sync.status.needsKey {
            Section {
                Button("Enter Recovery Key\u{2026}") { sync.beginRecoveryKeyEntry() }
                    .accessibilityIdentifier(MobileAccessibilityID.syncEnterRecoveryKeyButton)
                Button("Ask Another Device\u{2026}") { sync.askAnotherDevice() }
                    .accessibilityIdentifier(MobileAccessibilityID.syncAskAnotherDeviceButton)
                Button("Scan Pairing Code\u{2026}") { scans = true }
                    .accessibilityIdentifier(MobileAccessibilityID.syncScanPairingCodeButton)
                Button("Show Pairing Code\u{2026}") { sync.showPairingCode() }
                    .accessibilityIdentifier(MobileAccessibilityID.syncShowPairingCodeButton)
            } header: {
                Text("Rejoin sync")
            }
        } else {
            Section {
                Button("Scan Pairing Code\u{2026}") { scans = true }
                    .accessibilityIdentifier(MobileAccessibilityID.syncScanPairingCodeButton)
                Button("Show Pairing Code\u{2026}") { sync.showPairingCode() }
                    .accessibilityIdentifier(MobileAccessibilityID.syncShowPairingCodeButton)
            } header: {
                Text("Add a device")
            } footer: {
                Text(
                    "To add a Mac, show the code on the Mac and scan it with this \(device.name). To add an iPhone or "
                        + "iPad, show the code here and scan it there."
                )
            }
            Section {
                LabeledContent(
                    "Sync key",
                    value: sync.keyMode == .iCloudKeychain ? String(localized: "iCloud Keychain") : device.name
                )
                Button("Show Recovery Key\u{2026}") { Task { await sync.showRecoveryKey() } }
            } footer: {
                Text(verbatim: SyncCopy.keyLine(sync.keyMode ?? .thisDevice, device: device))
            }
        }
        Section {
            Button("Turn Off Sync") { sync.turnOff() }
                .accessibilityIdentifier(MobileAccessibilityID.syncTurnOffButton)
            Button("Choose Another Folder\u{2026}") { picksFolder = true }
            Button("Reset Sync\u{2026}", role: .destructive) {
                Task { if await sync.permitsProtectedAction() { confirmsReset = true } }
            }
            .accessibilityIdentifier(MobileAccessibilityID.syncResetButton)
            .confirmationDialog("Reset Sync?", isPresented: $confirmsReset, titleVisibility: .visible) {
                Button("Reset Sync", role: .destructive) { Task { await sync.reset() } }
            } message: {
                Text(verbatim: SyncCopy.resetMessage(sync.keyMode ?? .thisDevice, device: device))
            }
            Button("Leave Sync\u{2026}", role: .destructive) {
                Task { if await sync.permitsProtectedAction() { confirmsLeave = true } }
            }
            .accessibilityIdentifier(MobileAccessibilityID.syncLeaveButton)
            .confirmationDialog(
                String(localized: "Leave Sync on \(device.thisDevice)?"), isPresented: $confirmsLeave,
                titleVisibility: .visible
            ) {
                Button("Leave Sync", role: .destructive) { sync.leave() }
            } message: {
                Text(
                    "This \(device.name) stops syncing and removes its own files from the folder. Your other devices " +
                        "keep everything. Clips already here stay."
                )
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Turning sync off keeps this device in your sync, so turning it on again needs nothing.")
                switch sync.postQuantumReadiness {
                case .readyToRotate:
                    Text("""
                    All devices in this sync support post-quantum encryption. \
                    Use Reset Sync\u{2026} to rotate your sync key and remove older pairing grants.
                    """)
                case .waitingForPeers:
                    Text("""
                    Update your other devices to macOS 26 or iOS and iPadOS 26 or later \
                    before rotating to post-quantum sync keys.
                    """)
                case .notApplicable, .upToDate:
                    EmptyView()
                }
            }
        }
    }
}

private struct SyncStatusRow: View {
    let status: MobileSyncStatus

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(color).frame(width: 9, height: 9).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.title).font(.headline)
                Text(status.detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(MobileAccessibilityID.syncStatus)
    }

    private var color: Color {
        switch status.tone {
        case .good: .statusGood
        case .neutral: .secondary
        case .attention: .statusWarning
        case .problem: .statusBad
        }
    }
}
