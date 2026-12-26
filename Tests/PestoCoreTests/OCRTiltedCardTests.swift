// SPDX-License-Identifier: MIT
import AppKit
import Testing
@testable import PestoCore

/// Drawn rather than photographed, and read by the real recognizer: the corners it reports are what the fix relies on.
@Suite(
    "A bank card held at an angle",
    .enabled(if: VisionAvailability.canRecognizeText, "text recognition needs a real Mac")
)
struct OCRTiltedCardTests {
    @Test("the number is recognized as a card at every angle a hand holds it", arguments: [-10.0, -7, 0, 7, 10])
    @MainActor
    func whenTheCardIsTilted_thenItIsASecret(degrees: Double) async throws {
        let png = try #require(Self.card(turnedBy: degrees))

        let text = try #require(await OCRService().recognize(imageData: png))

        #expect(SensitiveContentDetector.detectAnywhere(in: text)?.category == .creditCard, "read: \(text)")
    }

    @MainActor
    private static func card(turnedBy degrees: Double) -> Data? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 1500, pixelsHigh: 1000, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 1500, height: 1000).fill()
        let turn = NSAffineTransform()
        turn.translateX(by: 750, yBy: 500)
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
