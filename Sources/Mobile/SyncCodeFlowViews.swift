// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

/// The pairing-code steps of the sync sheet (ADR 0121): the code this device shows, the one-tap Allow when a scan
/// arrives, waiting for the other device, allowing a device whose code this one scanned, and a code that ended.
struct SyncCodeFlowContent: View {
    let sync: MobileSync

    private var device: SyncDeviceKind {
        sync.deviceKind
    }

    var body: some View {
        switch sync.flow {
        case let .showingCode(payload, expiresAt):
            if let pending = sync.pendingJoin, pending.byCode, !sync.showsCodeToJoin {
                allow(name: pending.request.name, nameInUse: pending.nameInUse)
            } else {
                showing(payload: payload, expiresAt: expiresAt)
            }
        case .waitingForPeer:
            SyncCodeWaitingForPeer(sync: sync)
        case let .waitingForApproval(name):
            SyncCodeWaiting(sync: sync, name: name)
        case let .allowScanned(name, nameInUse):
            allow(name: name, nameInUse: nameInUse)
        case .codeExpired:
            Section {
                Text("Pairing codes work for five minutes. Show a new one when the other device is ready.")
            }
        case .codeScannedTwice:
            Section { Text(verbatim: SyncCopy.twoDevicesScannedCode(device)) }
        default:
            EmptyView()
        }
    }

    private func showing(payload: String, expiresAt: Date) -> some View {
        Section {
            MobilePairingCode(payload: payload, expiresAt: expiresAt) { sync.refresh() }
        } footer: {
            Text(
                sync.showsCodeToJoin
                    ? "Scan it with Pesto on an iPhone or iPad that\u{2019}s already in your sync. This "
                    + "\(device.name) joins as soon as that device allows it."
                    : "Scan it with Pesto on your other iPhone or iPad. To add a Mac, show the code on the Mac and "
                    + "scan it with this \(device.name)."
            )
        }
    }

    @ViewBuilder
    private func allow(name: String, nameInUse: Bool) -> some View {
        Section {
            HStack(spacing: 12) {
                Image("SyncBasil")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 44, height: 44)
                    .padding(6)
                    .background(
                        Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .accessibilityHidden(true)
                Text(
                    "\(SyncDeviceName.quoted(name)) will be able to read and add clips on every device in this sync. "
                        + "To remove it later, you\u{2019}ll need to reset sync. Allow only a device you\u{2019}re "
                        + "holding."
                )
            }
            if nameInUse {
                Label(
                    "A device in your sync already uses this name. If you only scanned once, choose "
                        + "Don\u{2019}t Allow.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(Color.statusBad)
            }
        }
        if nameInUse {
            // With the warning up, the safe answer is the prominent one; Allow stays, but plain.
            Section {
                Button { decline() } label: {
                    Text("Don\u{2019}t Allow").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.pestoProminent)
                Button("Allow") { accept() }.frame(maxWidth: .infinity, minHeight: 44)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    private func decline() {
        if let pending = sync.pendingJoin, pending.byCode { sync.deny(pending) } else { sync.cancelFlow() }
    }

    private func accept() {
        if let pending = sync.pendingJoin, pending.byCode { sync.approve(pending) } else { sync.allowScanned() }
    }
}

/// Waiting for iCloud Drive to deliver the scanned device's pairing file; if it takes more than 25 seconds,
/// offers to keep waiting or fall back.
private struct SyncCodeWaitingForPeer: View {
    let sync: MobileSync
    @State private var isSlow = false

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Image("SyncBasil")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 36, height: 36)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Connecting to your other device\u{2026}").font(.headline)
                    }
                    Text(
                        isSlow
                            ? "iCloud Drive hasn\u{2019}t delivered the other device\u{2019}s file yet. Keep Pesto "
                            + "open on both devices."
                            : "Waiting for iCloud Drive to finish syncing the pairing details."
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }
            if isSlow, !sync.isEnabled {
                Button("Compare Words Instead") {
                    sync.cancelFlow()
                    sync.askAnotherDevice()
                }
            }
        }
        .task {
            while !Task.isCancelled {
                sync.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(25))
            guard !Task.isCancelled else { return }
            isSlow = true
        }
    }
}

/// Waiting for the device whose code was scanned to allow this one; after two minutes it says the other device did
/// not answer and offers the words.
private struct SyncCodeWaiting: View {
    let sync: MobileSync
    let name: String
    @State private var timedOut = false

    var body: some View {
        Section {
            if timedOut {
                Text(
                    "\(SyncDeviceName.quoted(name)) didn\u{2019}t answer. Keep Pesto open on both and scan a new "
                        + "code, or compare words instead."
                )
                Button("Compare Words Instead") {
                    sync.cancelFlow()
                    sync.askAnotherDevice()
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(
                        "Allow this \(sync.deviceKind.name) on \(SyncDeviceName.quoted(name)). Keep Pesto open on both."
                    )
                }
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(120))
            guard !Task.isCancelled else { return }
            timedOut = true
            Announcer.announce(
                String(localized: "\(SyncDeviceName.quoted(name)) didn\u{2019}t answer."), priority: .high
            )
        }
    }
}

/// The code in Pesto's style with its countdown. It steps aside while the screen is recorded or mirrored until the
/// person says to show it, and VoiceOver never reads what it holds.
struct MobilePairingCode: View {
    static let side: CGFloat = 240
    let payload: String
    let expiresAt: Date
    let expired: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var image: UIImage?
    @State private var isCaptured = false
    @State private var shownAnyway = false
    @State private var asksToShow = false

    var body: some View {
        VStack(spacing: 10) {
            Group {
                if isCaptured, !shownAnyway {
                    VStack(spacing: 10) {
                        Image(systemName: "eye.slash").font(.title2).accessibilityHidden(true)
                        Text("Hidden while your screen is recorded").multilineTextAlignment(.center)
                        Button("Show Code\u{2026}") { asksToShow = true }
                    }
                    .frame(minWidth: Self.side, minHeight: Self.side)
                } else if let image {
                    Image(uiImage: image).interpolation(.none)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Pairing code")
                        .accessibilityAddTraits(.isImage)
                        .accessibilityIdentifier(MobileAccessibilityID.syncPairingCodeImage)
                        .frame(width: Self.side, height: Self.side)
                } else {
                    Color.clear.frame(width: Self.side, height: Self.side)
                }
            }
            PairingCountdown(expiresAt: expiresAt).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .background(SceneCaptureReader { isCaptured = $0 })
        .confirmationDialog("Show the Pairing Code?", isPresented: $asksToShow, titleVisibility: .visible) {
            Button("Show Code") { shownAnyway = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Anyone watching your screen can scan this code.")
        }
        .task(id: "\(scheme) \(payload)") {
            let jar = UIImage(named: "QRJar")?.cgImage
            image = PestoQRCode.image(
                message: Data(payload.utf8), side: Self.side, scale: 3, dark: scheme == .dark, jar: jar
            ).map { UIImage(cgImage: $0, scale: 3, orientation: .up) }
        }
        .task(id: expiresAt) {
            let wait = expiresAt.timeIntervalSinceNow + 0.5
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if !Task.isCancelled { expired() }
        }
    }
}
