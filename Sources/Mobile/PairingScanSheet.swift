// SPDX-License-Identifier: MIT
import AVFoundation
import PestoCore
import SwiftUI

/// Scanning a pairing code inside Pesto (ADR 0121): the camera explained before iOS asks, a code that cannot be used
/// said in place while scanning goes on, and other ways in on every state.
struct PairingScanSheet: View {
    let sync: MobileSync
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var availability = PairingScanSheet.currentAvailability()
    @State private var refusal: String?

    static func currentAvailability() -> PairingScanAvailability {
        PairingScanAvailability(
            supported: PairingScannerView.isSupported, available: PairingScannerView.isAvailable,
            access: .current
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                stage
                alternatives
            }
            .padding()
            .navigationTitle("Scan Pairing Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    @ViewBuilder
    private var stage: some View {
        switch availability {
        case .ready:
            PairingScannerView { text in
                if let reason = sync.scanPairingCode(text) {
                    if reason != refusal { Announcer.announce(reason, priority: .high) }
                    refusal = reason
                    return false
                }
                dismiss()
                return true
            } onUnavailable: {
                availability = .busy
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(alignment: .bottom) {
                if let refusal {
                    Text(refusal)
                        .font(.callout)
                        .padding(12)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(12)
                }
            }
            .accessibilityLabel("Camera")
            .accessibilityHint("Point it at the pairing code on your other device.")
        case .needsPermission:
            explainer(
                "Pesto Needs the Camera", "Pesto uses the camera only to scan the pairing code on your other device.",
                action: "Continue"
            ) {
                Task {
                    _ = await AVCaptureDevice.requestAccess(for: .video)
                    availability = Self.currentAvailability()
                }
            }
        case .denied:
            explainer(
                "Camera Access Is Off", "Turn on the camera for Pesto in Settings, or pair another way below.",
                action: "Open Settings"
            ) {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        case .restricted:
            explainer(
                "The Camera Is Turned Off",
                "Your organization or Screen Time turned off the camera. Pair another way below.",
                action: nil
            ) {}
        case .busy:
            explainer(
                "Camera Unavailable Right Now", "Another app or a call may be using it.", action: "Try Again"
            ) { availability = Self.currentAvailability() }
        case .unsupported:
            explainer("This Device Can\u{2019}t Scan Codes", "Pair another way below.", action: nil) {}
        }
    }

    private func explainer(
        _ title: LocalizedStringKey, _ detail: LocalizedStringKey, action: LocalizedStringKey?,
        perform: @escaping () -> Void
    )
    -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "qrcode.viewfinder").font(.largeTitle).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let action {
                Button(action: perform) { Text(action).frame(maxWidth: .infinity, minHeight: 44) }
                    .buttonStyle(.pestoProminent)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var alternatives: some View {
        VStack(spacing: 8) {
            Button {
                dismiss()
                sync.showPairingCode()
            } label: {
                Text("Show Pairing Code Instead").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            if sync.flow == .needsKey {
                Button {
                    dismiss()
                    sync.askAnotherDevice()
                } label: {
                    Text("Compare Words Instead").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
    }
}
