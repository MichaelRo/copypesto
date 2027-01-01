// SPDX-License-Identifier: MIT
import AppKit
import XCTest

/// The WCAG contrast of a label as drawn on the screen: its commonest pixel is the ground, the pixel furthest from it
/// the ink. Smoothed edges can only make the ink paler, so the answer is never better than the text really is.
enum ScreenContrast {
    /// WCAG AA for text under 18 pt.
    static let smallText = 4.5

    @MainActor
    static func ratio(at frame: CGRect) -> Double? {
        guard let image = XCUIScreen.main.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let screen = NSScreen.screens.first?.frame, screen.width > 0 else { return nil }
        let scale = CGFloat(image.width) / screen.width
        let pixels = frame.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        return image.cropping(to: pixels).flatMap(ratio(in:))
    }

    static func ratio(in image: CGImage) -> Double? {
        let (width, height) = (image.width, image.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var counts: [Int: Int] = [:]
        for index in stride(from: 0, to: bytes.count, by: 4) {
            counts[Int(bytes[index]) << 16 | Int(bytes[index + 1]) << 8 | Int(bytes[index + 2]), default: 0] += 1
        }
        guard let ground = counts.max(by: { $0.value < $1.value })?.key else { return nil }
        return counts.keys.map { ratio(luminance(ground), luminance($0)) }.max()
    }

    private static func ratio(_ one: Double, _ other: Double) -> Double {
        (max(one, other) + 0.05) / (min(one, other) + 0.05)
    }

    private static func luminance(_ rgb: Int) -> Double {
        let channels = [rgb >> 16 & 0xFF, rgb >> 8 & 0xFF, rgb & 0xFF].map { byte -> Double in
            let value = Double(byte) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
    }
}
