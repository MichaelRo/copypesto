// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// The pairing code on this Mac (ADR 0017). To add a device it turns in place into the one-tap Allow when the scanner's
/// request arrives; to join, it waits for the grant. The code is covered while the screen is shared until the person
/// says to show it, and VoiceOver never reads what it holds.
struct SyncShowCodeSheet: View {
    @Environment(AppState.self) private var appState
    @AppStorage(Setting.screenSharingPrivacy) private var screenSharingPrivacy
    let controller: SyncController
    let payload: String
    let expiresAt: Date
    /// A fixed clock for pictures; the sheet ticks on its own otherwise.
    var now: Date?
    @State private var shownAnyway = false
    @State private var asksToShow = false

    var body: some View {
        if let pending = controller.pendingJoin, pending.byCode, !controller.showsCodeToJoin {
            SyncCodeAllowSheet(controller: controller, pending: pending)
        } else {
            code
        }
    }

    private var joining: Bool {
        controller.showsCodeToJoin
    }

    private var code: some View {
        SyncSheetFrame(title: "Scan with Pesto on Your iPhone or iPad") {
            Text(
                joining
                    ? "On an iPhone or iPad that\u{2019}s already in your sync, open Pesto and go to Settings \u{203A} "
                    + "Sync \u{203A} Scan Pairing Code. The Camera app can\u{2019}t read this code."
                    : "In Pesto on your iPhone or iPad, go to Settings \u{203A} Sync \u{203A} Scan Pairing Code. "
                    + "The Camera app can\u{2019}t read this code."
            )
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                codeOrCover
                Spacer()
            }
            countdown
            if joining {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("This Mac joins as soon as the other device allows it.").pestoCaption()
                }
            }
        } actions: {
            Button("Cancel", role: .cancel) { controller.cancelFlow() }.keyboardShortcut(.cancelAction)
        }
        .task(id: expiresAt) {
            // The controller ends the code on its next look; look at the moment it runs out, not up to 3 s later.
            let wait = expiresAt.timeIntervalSinceNow + 0.5
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if !Task.isCancelled { controller.refresh() }
        }
        .confirmationDialog("Show the Pairing Code?", isPresented: $asksToShow, titleVisibility: .visible) {
            Button("Show Code") { shownAnyway = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Anyone watching your screen can scan this code.")
        }
    }

    @ViewBuilder
    private var codeOrCover: some View {
        if appState.isContentCovered(screenSharingPrivacy: screenSharingPrivacy), !shownAnyway {
            VStack(spacing: 10) {
                Image(systemName: "eye.slash").font(.title2).accessibilityHidden(true)
                Text("Hidden while your screen is shared").font(.callout)
                Button("Show Code\u{2026}") { asksToShow = true }
            }
            .frame(width: PairingCodeImage.side, height: PairingCodeImage.side)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.primary.opacity(0.06)))
        } else {
            PairingCodeImage(payload: payload)
        }
    }

    private var countdown: some View {
        PairingCountdown(expiresAt: expiresAt, now: now)
            .pestoCaption()
            .frame(maxWidth: .infinity)
    }
}

/// The one tap after a device scanned this Mac's code: what allowing it means, and a warning when the name is taken.
/// With the warning up, Don't Allow is the default and sits trailing, and Esc declines.
struct SyncCodeAllowSheet: View {
    @Environment(\.pestoAccent) private var accent
    let controller: SyncController
    let pending: SyncPendingJoin

    var body: some View {
        let name = SyncDeviceName.quoted(pending.request.name)
        return SyncSheetFrame(title: "Allow \(name) to Join?") {
            HStack(spacing: 10) {
                Image(systemName: "qrcode.viewfinder")
                    .font(.title2)
                    .foregroundStyle(accent)
                    .frame(width: 40, height: 40)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                Text(
                    "\(name) will be able to read and add clips on every device in this sync. To remove it later, "
                        + "you\u{2019}ll need to reset sync. Allow only a device you\u{2019}re holding."
                )
                .fixedSize(horizontal: false, vertical: true)
            }
            if pending.nameInUse {
                Label {
                    Text(
                        "A device in your sync already uses this name. If you only scanned once, click Don\u{2019}t "
                            + "Allow."
                    )
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.statusBad)
                }
                .font(.callout)
            }
        } actions: {
            if pending.nameInUse {
                Button("Allow") { controller.allow(pending) }
                    .accessibilityIdentifier(AccessibilityID.syncAllowButton)
                Button("Don\u{2019}t Allow") { controller.deny(pending) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.pestoProminent)
                    .accessibilityIdentifier(AccessibilityID.syncDenyButton)
            } else {
                Button("Don\u{2019}t Allow", role: .cancel) { controller.deny(pending) }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier(AccessibilityID.syncDenyButton)
                Button("Allow") { controller.allow(pending) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.pestoProminent)
                    .accessibilityIdentifier(AccessibilityID.syncAllowButton)
            }
        }
        .onExitCommand { controller.deny(pending) }
        .onAppear {
            Announcer.announce(SyncCopy.pairingRequestAnnouncement(pending.request.name), priority: .high)
        }
    }
}

/// The code drawn in Pesto's style, dark on light in both appearances; the drawing is made once per code and
/// appearance, off the body.
struct PairingCodeImage: View {
    static let side: CGFloat = 220
    @Environment(\.colorScheme) private var scheme
    let payload: String
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).interpolation(.none)
            } else {
                Color.clear
            }
        }
        .frame(width: Self.side, height: Self.side)
        .task(id: "\(scheme) \(payload)") {
            image = CompanionQRCode.image(message: Data(payload.utf8), side: Self.side, dark: scheme == .dark)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pairing code")
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier(AccessibilityID.syncPairingCodeImage)
    }
}

/// A code that ran out, or that two devices scanned: say so, and offer a new one.
struct SyncCodeEndedSheet: View {
    let controller: SyncController
    let scannedTwice: Bool

    var body: some View {
        SyncSheetFrame(title: scannedTwice ? "Two Devices Scanned This Code" : "Code Expired") {
            Text(
                verbatim: scannedTwice
                    ? SyncCopy.twoDevicesScannedCode()
                    : "Pairing codes work for five minutes. Show a new one when the other device is ready."
            )
            .fixedSize(horizontal: false, vertical: true)
        } actions: {
            Button("Close", role: .cancel) { controller.cancelFlow() }.keyboardShortcut(.cancelAction)
            Button("Show New Code") { controller.showPairingCode() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.pestoProminent)
                .accessibilityIdentifier(AccessibilityID.syncShowNewCodeButton)
        }
        .onAppear {
            let flow: SyncFlow = scannedTwice ? .codeScannedTwice : .codeExpired
            if let line = SyncCopy.pairingAnnouncement(flow, device: .mac) { Announcer.announce(line, priority: .high) }
        }
    }
}
