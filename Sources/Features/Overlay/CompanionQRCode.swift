// SPDX-License-Identifier: MIT
import AppKit
import CoreGraphics

/// A QR code of a link for a phone's camera, in Pesto's style (`PestoQRCode`, ADR 0106). Nothing is fetched.
@MainActor
enum CompanionQRCode {
    static let pixelsPerPoint: CGFloat = 3
    /// The popover asks on every SwiftUI pass, and a drawing costs a Core Image context; there is one link today.
    private static var drawn: [String: NSImage] = [:]

    static func image(for url: URL, side: CGFloat) -> NSImage? {
        let key = "\(side) \(url.absoluteString)"
        if let image = drawn[key] { return image }
        let image = image(message: Data(url.absoluteString.utf8), side: side, dark: false)
        if let image, drawn.count < 4 { drawn[key] = image }
        return image
    }

    /// The Basil jar in the middle comes from the app's own icon.
    static func image(message: Data, side: CGFloat, dark: Bool) -> NSImage? {
        let jar = NSImage(named: "AppIconBasil")?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        guard let image = PestoQRCode.image(
            message: message, side: side, scale: pixelsPerPoint, dark: dark, jar: jar
        ) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: side, height: side))
    }
}
