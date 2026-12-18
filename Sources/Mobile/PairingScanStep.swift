// SPDX-License-Identifier: MIT
import AVFoundation
import PestoCore
import SwiftUI

/// Scanning a pairing code inside Pesto (ADR 0017), as a step of the sync sheet rather than a sheet of its own, so a
/// scan that moves the flow on never has to present a second sheet over the first. The camera is explained before iOS
/// asks, a code that cannot be used is said in place while scanning goes on, and the other ways in stay pinned at the
/// bottom at every text size.
struct PairingScanStep: View {
    let sync: MobileSync
    let close: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var availability = PairingScanStep.currentAvailability()
    @State private var refusal: String?

    static func currentAvailability() -> PairingScanAvailability {
        PairingScanAvailability(
            supported: PairingScannerView.isSupported, available: PairingScannerView.isAvailable,
            access: .current
        )
    }

    var body: some View {
        NavigationStack {
            stage
                .safeAreaInset(edge: .bottom) { alternatives }
                .navigationTitle("Scan Pairing Code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) }
                }
            #if DEBUG
                .task {
                    guard LaunchMode.current == .uiTest,
                          let sim = ProcessInfo.processInfo.environment["PESTO_UITEST_SIMULATED_QR"],
                          !sim.isEmpty else { return }
                    let payload: String = if sim == "peer-pairing-code",
                                             let url = sync.controller?.folderURL.deletingLastPathComponent()
                                                 .appendingPathComponent("peer-pairing-code.txt"),
                                                 let text = try? String(contentsOf: url, encoding: .utf8)
                    {
                        text.trimmingCharacters(in: .whitespacesAndNewlines)
                    } else {
                        sim
                    }
                    if let reason = sync.scanPairingCode(payload) {
                        refusal = reason
                    } else {
                        close()
                    }
                }
            #endif
        }
    }

    @ViewBuilder
    private var stage: some View {
        switch availability {
        case .ready:
            camera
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
                "Your organization or Screen Time turned off the camera. Pair another way below.", action: nil
            ) {}
        case .busy:
            explainer("Camera Unavailable Right Now", "Another app or a call may be using it.", action: "Try Again") {
                availability = Self.currentAvailability()
            }
        case .unsupported:
            explainer("This Device Can\u{2019}t Scan Codes", "Pair another way below.", action: nil) {}
        }
    }

    private var camera: some View {
        PairingScannerView { text in
            if let reason = sync.scanPairingCode(text) {
                if reason != refusal { Announcer.announce(reason, priority: .high) }
                refusal = reason
                return false
            }
            close()
            return true
        } onUnavailable: {
            availability = .busy
        }
        .accessibilityLabel("Camera")
        .accessibilityHint("Point it at the pairing code on your other device.")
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
        .padding([.horizontal, .top])
    }

    private func explainer(
        _ title: LocalizedStringKey, _ detail: LocalizedStringKey, action: LocalizedStringKey?,
        perform: @escaping () -> Void
    )
    -> some View {
        ScrollView {
            VStack(spacing: 12) {
                Image(systemName: "qrcode.viewfinder").font(.largeTitle).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(title).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if let action {
                    Button(action: perform) { Text(action).frame(maxWidth: .infinity, minHeight: 44) }
                        .buttonStyle(.pestoProminent)
                }
            }
            .padding()
            .padding(.top, 32)
            .frame(maxWidth: .infinity)
        }
    }

    private var alternatives: some View {
        VStack(spacing: 8) {
            Button {
                sync.showPairingCode()
                close()
            } label: {
                Text("Show Pairing Code Instead").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            if sync.flow == .needsKey {
                Button {
                    sync.askAnotherDevice()
                    close()
                } label: {
                    Text("Compare Words Instead").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .background(.bar)
    }
}
