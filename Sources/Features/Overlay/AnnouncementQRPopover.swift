// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The announcement's link as a QR code to scan with a phone, beside a button that opens it on this Mac (ADR 0106).
struct AnnouncementQRPopover: View {
    let url: URL
    let open: () -> Void
    let done: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            if let image = CompanionQRCode.image(for: url, side: 188) {
                Image(nsImage: image)
                    .frame(width: 188, height: 188)
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                    .accessibilityLabel(Text("QR code for the App Store"))
                    .accessibilityIdentifier(AccessibilityID.announcementQRCode)
            }
            Text("Scan with your iPhone or iPad camera.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Done", action: done)
                    .accessibilityIdentifier(AccessibilityID.announcementDoneButton)
                Button("Open App Store", action: open)
                    .buttonStyle(.pestoProminent)
                    .accessibilityIdentifier(AccessibilityID.announcementOpenStoreButton)
            }
        }
        .padding(16)
        .frame(width: 220)
    }
}
