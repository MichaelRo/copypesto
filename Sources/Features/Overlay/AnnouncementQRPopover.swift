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
            if let image = CompanionQRCode.image(for: url, side: 160) {
                Image(nsImage: image)
                    .interpolation(.none)
                    .frame(width: 160, height: 160)
                    .padding(8)
                    .background(.white, in: RoundedRectangle(cornerRadius: 8))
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
