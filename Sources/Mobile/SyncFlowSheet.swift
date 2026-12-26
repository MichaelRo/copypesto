// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Whichever step of turning sync on or joining the controller is at, one sheet per step, as on the Mac.
struct SyncFlowSheet: View {
    let sync: MobileSync
    @AppStorage(Setting.syncIncludesSecrets) private var includesSecrets: Bool
    @State private var recoveryKey = ""
    @State private var copiedRecoveryKey = false
    @State private var confirmsReset = false
    /// Set by Settings to open on the scanner; the needs-key step opens it here.
    var scanning: Binding<Bool> = .constant(false)
    @State private var scansHere = false

    private var device: SyncDeviceKind {
        sync.deviceKind
    }

    private var mode: SyncKeyMode {
        sync.keyMode ?? .thisDevice
    }

    /// The scanner is a step of this sheet only before a scan has moved the flow on.
    static func showsScanner(requested: Bool, flow: SyncFlow) -> Bool {
        requested && (flow == .idle || flow == .needsKey)
    }

    private var showsScanner: Bool {
        Self.showsScanner(requested: scansHere || scanning.wrappedValue, flow: sync.flow)
    }

    var body: some View {
        Group {
            if showsScanner {
                PairingScanStep(sync: sync) {
                    scansHere = false
                    scanning.wrappedValue = false
                }
            } else {
                NavigationStack {
                    Form { content }
                        .navigationTitle(title)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { toolbar }
                }
            }
        }
        .interactiveDismissDisabled(sync.flow.isRecoveryKey || sync.flow.isAllowingByCode(sync.pendingJoin))
        .onChange(of: sync.flow) { _, flow in
            if let line = SyncCopy
                .pairingAnnouncement(flow, device: device) { Announcer.announce(line, priority: .high) }
        }
        .onChange(of: sync.pendingJoin?.byCode == true) { _, byCode in
            guard byCode, let pending = sync.pendingJoin else { return }
            Announcer.announce(SyncCopy.pairingRequestAnnouncement(pending.request.name), priority: .high)
        }
        .confirmationDialog("Reset Sync?", isPresented: $confirmsReset, titleVisibility: .visible) {
            Button("Reset Sync", role: .destructive) { Task { await sync.reset() } }
        } message: {
            Text(verbatim: SyncCopy.resetMessage(mode, device: device))
        }
    }

    private var title: String {
        switch sync.flow {
        case .idle, .setUp: String(localized: "Turn On Sync")
        case .joinOffer: String(localized: "Join Your Sync")
        case .iCloudKeychainOff: String(localized: "iCloud Keychain Is Off")
        case .needsKey, .waitingForApproval: String(localized: "This \(device.name) Needs the Key")
        case let .waitingForPeer(role):
            if role == .join {
                String(localized: "Add a Device")
            } else {
                String(localized: "This \(device.name) Needs the Key")
            }
        case .showingCode:
            if let pending = sync.pendingJoin, pending.byCode, !sync.showsCodeToJoin {
                String(localized: "Allow \(SyncDeviceName.quoted(pending.request.name)) to Join?")
            } else {
                String(localized: "Pairing Code")
            }
        case let .allowScanned(name, _): String(localized: "Allow \(SyncDeviceName.quoted(name)) to Join?")
        case .codeExpired: String(localized: "Code Expired")
        case .codeScannedTwice: String(localized: "Two Devices Scanned This Code")
        case .chooseApprover: String(localized: "Choose a Device")
        case .pairing: String(localized: "Check These Words")
        case .enterRecoveryKey: String(localized: "Recovery Key")
        case .recoveryKey: String(localized: "Your Recovery Key")
        case .failed: String(localized: "Sync Needs Attention")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch sync.flow {
        case .idle: EmptyView()
        case .setUp: setUp
        case let .joinOffer(here, synced): joinOffer(here: here, synced: synced)
        case .iCloudKeychainOff:
            Section {
                Text(verbatim: SyncCopy.keychainOffLead(device))
            } footer: {
                Text("Turn it on in the Settings app, or join with a recovery key instead.")
            }
            Section { Button("Enter Recovery Key\u{2026}") { sync.beginRecoveryKeyEntry() } }
        case .needsKey:
            Section { Text(verbatim: SyncCopy.needsKeyLead(mode, device: device)) }
            Section {
                Button("Scan Pairing Code\u{2026}") { scansHere = true }
                    .accessibilityIdentifier(MobileAccessibilityID.syncScanPairingCodeButton)
                Button("Show Pairing Code\u{2026}") { sync.showPairingCode() }
                    .accessibilityIdentifier(MobileAccessibilityID.syncShowPairingCodeButton)
            } footer: {
                Text(
                    "Scan the code your Mac shows in Settings \u{203A} Data \u{203A} Sync, or show a code for an "
                        + "iPhone or iPad that\u{2019}s already in your sync."
                )
            }
            Section {
                Button("Compare Words with Another Device\u{2026}") { sync.askAnotherDevice() }
                    .accessibilityIdentifier(MobileAccessibilityID.syncAskAnotherDeviceButton)
                Button("Enter Recovery Key\u{2026}") { sync.beginRecoveryKeyEntry() }
                    .accessibilityIdentifier(MobileAccessibilityID.syncEnterRecoveryKeyButton)
            } footer: {
                Text("Another device shows a request, and you check that the words on both screens match.")
            }
            Section {
                Button("Reset Sync\u{2026}", role: .destructive) {
                    Task { if await sync.permitsProtectedAction() { confirmsReset = true } }
                }
            }
        case let .chooseApprover(devices):
            Section {
                ForEach(devices) { device in
                    Button(SyncDeviceName.isolated(device.name)) { sync.askForKey(from: device.id) }
                }
            } header: {
                Text("Which device do you have at hand?")
            } footer: {
                Text("It shows a request, and you check that the words on both screens match.")
            }
        case let .pairing(words, approver):
            Section {
                Text("\(approver) shows a request from this \(device.name). Confirm both screens show the same words.")
                SyncWordsGrid(words: words)
            }
            Section {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Waiting for the other device to allow it\u{2026}").foregroundStyle(.secondary)
                }
            }
        case .enterRecoveryKey:
            Section {
                TextField("Recovery key", text: $recoveryKey, axis: .vertical)
                    .font(.body.monospaced())
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier(MobileAccessibilityID.syncRecoveryKeyField)
            } footer: {
                Text("The key shown when sync was turned on, or after Reset Sync.")
            }
            Section {
                Button("Reset Sync\u{2026}", role: .destructive) {
                    Task { if await sync.permitsProtectedAction() { confirmsReset = true } }
                }
            }
        case let .recoveryKey(key):
            Section {
                Text(verbatim: SyncCopy.recoveryKeyLead(mode, device: device))
            }
            Section {
                Text(key)
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                    .accessibilityIdentifier(MobileAccessibilityID.syncRecoveryKey)
                Button {
                    MobileClipboard.write(.text(key), protected: true)
                    copiedRecoveryKey = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copiedRecoveryKey = false
                    }
                } label: {
                    Label(
                        copiedRecoveryKey ? "Copied" : "Copy",
                        systemImage: copiedRecoveryKey ? "checkmark" : "doc.on.doc"
                    )
                }
            } footer: {
                Text("A copy stays on this device and leaves the clipboard after two minutes.")
            }
        case let .failed(message):
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title2)
                            .foregroundStyle(Color.statusWarning)
                            .accessibilityHidden(true)
                        Text("Sync couldn\u{2019}t finish")
                            .font(.headline)
                    }
                    Text(message)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Your clips on this \(device.name) are safe and untouched.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            if sync.lastFailureRetryAction != .none || sync.lastFailureCanReset {
                Section {
                    if sync.lastFailureRetryAction != .none {
                        let busy = sync.isTurningOn || sync.isResetting
                        Button {
                            Task { await sync.retryLastFailure() }
                        } label: {
                            if busy {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text("Trying Again\u{2026}")
                                }
                            } else {
                                Label("Try Again", systemImage: "arrow.clockwise")
                            }
                        }
                        .disabled(busy)
                    }
                    if sync.lastFailureCanReset {
                        Button("Reset Sync\u{2026}", role: .destructive) {
                            Task { if await sync.permitsProtectedAction() { confirmsReset = true } }
                        }
                    }
                }
            }
        case .showingCode, .codeExpired, .codeScannedTwice, .waitingForPeer, .waitingForApproval, .allowScanned:
            SyncCodeFlowContent(sync: sync)
        }
    }

    @ViewBuilder
    private var setUp: some View {
        Section {
            Text(verbatim: SyncCopy.intro(device))
        }
        Section {
            if let folder = sync.folderName {
                Text("Encrypted files go to **\(folder)**.")
            }
            Text(verbatim: SyncCopy.keyLine(mode, device: device))
            Text("Clips with secrets stay on this \(device.name) unless you choose.")
            Text("Deleting a clip on one device deletes it on all. Sync is not a backup.")
            Text("iCloud can see how many devices you have, file sizes and when files change, not your clips.")
        }
        .font(.subheadline)
        Section {
            Toggle("Also sync clips with secrets", isOn: $includesSecrets)
        }
    }

    private func joinOffer(here: Int, synced: Int) -> some View {
        Section {
            LabeledContent("Clips on this \(device.name)", value: here.formatted())
            if sync.isSurveyingGroup {
                LabeledContent("Clips already synced") {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Loading\u{2026}").foregroundStyle(.secondary)
                    }
                }
            } else {
                LabeledContent("Clips already synced", value: synced.formatted())
            }
        } footer: {
            Text("Nothing is deleted. Clips are merged both ways, and Pesto stays usable while it runs.")
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        switch sync.flow {
        case .setUp:
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { sync.cancelFlow() } }
            ToolbarItem(placement: .confirmationAction) {
                if sync.isTurningOn {
                    ProgressView()
                        .accessibilityLabel("Checking sync folder")
                } else {
                    Button("Turn On") { Task { await sync.turnOn() } }
                }
            }
        case .joinOffer:
            ToolbarItem(placement: .cancellationAction) { Button("Not Now") { sync.cancelFlow() } }
            ToolbarItem(placement: .confirmationAction) { Button("Join and Merge") { sync.confirmJoin() } }
        case .enterRecoveryKey:
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { sync.cancelFlow() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Continue") { Task { await sync.useRecoveryKey(recoveryKey) } }
                    .disabled(recoveryKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        case .recoveryKey, .failed:
            ToolbarItem(placement: .confirmationAction) { Button("Done") { sync.cancelFlow() } }
        case .showingCode:
            if let pending = sync.pendingJoin, pending.byCode, !sync.showsCodeToJoin {
                if !pending.nameInUse {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Don\u{2019}t Allow") { sync.deny(pending) }
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("Allow") { sync.approve(pending) } }
                }
            } else {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { sync.cancelFlow() } }
            }
        case let .allowScanned(_, nameInUse):
            if !nameInUse {
                ToolbarItem(placement: .cancellationAction) { Button("Don\u{2019}t Allow") { sync.cancelFlow() } }
                ToolbarItem(placement: .confirmationAction) { Button("Allow") { sync.allowScanned() } }
            }
        case .codeExpired, .codeScannedTwice:
            ToolbarItem(placement: .cancellationAction) { Button("Close") { sync.cancelFlow() } }
            ToolbarItem(placement: .confirmationAction) { Button("Show New Code") { sync.showPairingCode() } }
        case .idle, .iCloudKeychainOff, .needsKey, .chooseApprover, .pairing, .waitingForPeer, .waitingForApproval:
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { sync.cancelFlow() } }
        }
    }
}

extension SyncFlow {
    fileprivate var isRecoveryKey: Bool {
        if case .recoveryKey = self { return true }
        return false
    }

    /// A one-tap decision is on screen: it is answered with a button, never swiped away by accident.
    func isAllowingByCode(_ pending: SyncPendingJoin?) -> Bool {
        if case .allowScanned = self { return true }
        if case .showingCode = self { return pending?.byCode == true }
        return false
    }
}

/// The eight pairing words in two rows of four, numbered, as both screens show them.
struct SyncWordsGrid: View {
    let words: [String]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
            ForEach(Array(stride(from: 0, to: words.count, by: 4)), id: \.self) { start in
                GridRow {
                    ForEach(start..<min(start + 4, words.count), id: \.self) { index in
                        Text(words[index]).font(.body.monospaced().weight(.semibold))
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(MobileAccessibilityID.syncPairingWords)
    }
}
