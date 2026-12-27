// SPDX-License-Identifier: MIT
import AppKit
import ImageIO
import Testing
@testable import PestoCore

/// Drawn rather than photographed, and read by the real recognizer: the corners it reports are what the fix relies on.
@Suite("A bank card held at an angle")
struct OCRTiltedCardTests {
    @Test(
        "the number is recognized as a card at every angle a hand holds it",
        .enabled(if: VisionAvailability.canRecognizeText, "text recognition needs a real Mac"),
        arguments: [-10.0, -7, 0, 7, 10]
    )
    @MainActor
    func whenTheCardIsTilted_thenItIsASecret(degrees: Double) async throws {
        let png = try #require(Self.card(turnedBy: degrees))

        let text = try #require(await OCRService().recognize(imageData: png))

        #expect(SensitiveContentDetector.detectAnywhere(in: text)?.category == .creditCard, "read: \(text)")
    }

    @Test(
        "nor does it matter where in the photo the card is",
        .enabled(if: VisionAvailability.canRecognizeText, "text recognition needs a real Mac"),
        arguments: [-25.0, 25]
    )
    @MainActor
    func whenTheCardIsInACorner_thenNoDigitIsCut(degrees: Double) async throws {
        let png = try #require(Self.card(
            turnedBy: degrees, size: NSSize(width: 2400, height: 3200),
            center: NSPoint(x: degrees < 0 ? 900 : 1500, y: 2500)
        ))

        let text = try #require(await OCRService().recognize(imageData: png))

        #expect(SensitiveContentDetector.detectAnywhere(in: text)?.category == .creditCard, "read: \(text)")
    }

    @Test("a picture turned level keeps its corners, within the most pixels anything decodes at")
    func whenTurnedLevel_thenNothingIsCut() throws {
        let png = try #require(Self.blank(NSSize(width: 6000, height: 4000)))
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))

        let level = try #require(TextRowStraightener.leveled(image, tilt: 30 * .pi / 180))

        let whole = 6000 * cos(30 * Double.pi / 180) + 4000 * sin(30 * Double.pi / 180)
        let tall = 6000 * sin(30 * Double.pi / 180) + 4000 * cos(30 * Double.pi / 180)
        #expect(level.width * level.height <= ImageDownsampler.maxDecodedPixels)
        #expect(abs(Double(level.width) / Double(level.height) - whole / tall) < 0.01)
        #expect(TextRowStraightener.leveled(image, tilt: 0) == nil)
    }

    private static func blank(_ size: NSSize) -> Data? {
        NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0,
            bitsPerPixel: 0
        )?.representation(using: .png, properties: [:])
    }

    @MainActor
    private static func card(
        turnedBy degrees: Double, size: NSSize = NSSize(width: 1500, height: 1000),
        center: NSPoint = NSPoint(x: 750, y: 500)
    )
    -> Data? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        let turn = NSAffineTransform()
        turn.translateX(by: center.x, yBy: center.y)
        turn.rotate(byDegrees: degrees)
        turn.translateX(by: -750, yBy: -500)
        turn.concat()
        let digits: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 76, weight: .medium), .foregroundColor: NSColor.black
        ]
        let small: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 40, weight: .medium), .foregroundColor: NSColor.black
        ]
        for (index, group) in ["4532", "0151", "1283", "0366"].enumerated() {
            (group as NSString).draw(at: NSPoint(x: 220 + index * 280, y: 450), withAttributes: digits)
        }
        ("MAIN BANK" as NSString).draw(at: NSPoint(x: 220, y: 700), withAttributes: small)
        ("VALID THRU 09/29" as NSString).draw(at: NSPoint(x: 560, y: 380), withAttributes: small)
        ("A PERSON" as NSString).draw(at: NSPoint(x: 220, y: 290), withAttributes: small)
        return rep.representation(using: .png, properties: [:])
    }
}
