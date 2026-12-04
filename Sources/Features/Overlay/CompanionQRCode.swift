// SPDX-License-Identifier: MIT
import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// A QR code of a link for a phone's camera, drawn on the Mac with Core Image; nothing is fetched (ADR 0106).
@MainActor
enum CompanionQRCode {
    static func image(for url: URL, side: CGFloat) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let code = filter.outputImage, code.extent.width > 0, side > 0 else { return nil }
        // Whole-pixel modules at twice the point size stay sharp on a Retina display; nearest sampling keeps the edges
        // hard so a camera reads the code at a distance.
        let scale = max(1, (side * 2 / code.extent.width).rounded(.up))
        let scaled = code.samplingNearest().transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: side, height: side))
    }
}
