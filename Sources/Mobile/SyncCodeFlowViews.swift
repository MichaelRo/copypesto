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
                    + "\(device.name) joins as soon as it allows it."
                    : "Scan it with Pesto on your other iPhone or iPad. To add a Mac, show the code on the Mac and "
                    + "scan it with this \(device.name)."
            )
        }
    }

    private func allow(name: String, nameInUse: Bool) -> some View {
        Section {
            Text(
                "\(SyncDeviceName.quoted(name)) will be able to read and add clips on every device in this sync. To "
                    + "remove it later, you\u{2019}ll need to reset sync. Allow only a device you\u{2019}re holding."
            )
            if nameInUse {
                Label(
                    "A device in your sync already uses this name. If you only scanned once, choose "
                        + "Don\u{2019}t Allow.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(Color.statusBad)
            }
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
            if !Task.isCancelled { timedOut = true }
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

    var body: some View {
        VStack(spacing: 10) {
            Group {
                if isCaptured, !shownAnyway {
                    VStack(spacing: 10) {
                        Image(systemName: "eye.slash").font(.title2).accessibilityHidden(true)
                        Text("Hidden while your screen is recorded")
                        Button("Show Code") { shownAnyway = true }
                    }
                } else if let image {
                    Image(uiImage: image).interpolation(.none)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Pairing code")
                        .accessibilityAddTraits(.isImage)
                } else {
                    Color.clear
                }
            }
            .frame(width: Self.side, height: Self.side)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, Int(expiresAt.timeIntervalSince(context.date).rounded(.up)))
                Text(
                    "Expires in \(Duration.seconds(left).formatted(.time(pattern: .minuteSecond))) \u{00B7} Works once"
                )
                .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                .accessibilityLabel(Text(CountText.pairingCodeMinutesLeft((left + 59) / 60)))
            }
        }
        .frame(maxWidth: .infinity)
        .background(SceneCaptureReader { isCaptured = $0 })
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
