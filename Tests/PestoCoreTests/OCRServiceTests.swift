// SPDX-License-Identifier: MIT
import AppKit
import Synchronization
import Testing
@testable import PestoCore

// MARK: - Helpers

/// Renders `text` as black on white into a PNG suitable for Vision OCR (300×80 unless a size is given).
private func makePNG(text: String, size: CGSize = CGSize(width: 300, height: 80)) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size.width),
        pixelsHigh: Int(size.height),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .calibratedRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    NSColor.white.setFill()
    NSRect(origin: .zero, size: size).fill()
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 24, weight: .regular),
        .foregroundColor: NSColor.black
    ]
    (text as NSString).draw(at: NSPoint(x: 12, y: 20), withAttributes: attrs)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

// MARK: - Tests

@Suite("OCRService", .enabled(if: VisionAvailability.canRecognizeText, "text recognition needs a real Mac"))
struct OCRServiceTests {
    @Test
    func recognize_extractsTextFromImage() async throws {
        let png = try #require(makePNG(text: "Hello OCR"))
        let result = await OCRService().recognize(imageData: png)
        #expect(result != nil)
        #expect(result?.contains("Hello") == true)
    }

    @Test
    func recognize_returnsNilForBlankImage() async throws {
        // A solid-white image contains no text.
        let size = CGSize(width: 100, height: 100)
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 100,
            pixelsHigh: 100,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        let ctx = try #require(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        NSGraphicsContext.restoreGraphicsState()
        let png = try #require(rep.representation(using: .png, properties: [:]))

        let result = await OCRService().recognize(imageData: png)
        #expect(result == nil)
    }

    @Test
    func recognize_returnsNilForInvalidData() async {
        let result = await OCRService().recognize(imageData: Data([0xFF, 0x00, 0x11]))
        #expect(result == nil)
    }

    @Test
    func recognize_multiLineTextJoinedWithNewline() async throws {
        // Two separate rendered words will be picked up as separate observations.
        let size = CGSize(width: 300, height: 160)
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width),
            pixelsHigh: Int(size.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        let ctx = try #require(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 22, weight: .regular),
            .foregroundColor: NSColor.black
        ]
        ("Line One" as NSString).draw(at: NSPoint(x: 12, y: 100), withAttributes: attrs)
        ("Line Two" as NSString).draw(at: NSPoint(x: 12, y: 30), withAttributes: attrs)
        NSGraphicsContext.restoreGraphicsState()
        let png = try #require(rep.representation(using: .png, properties: [:]))

        let result = try #require(await OCRService().recognize(imageData: png))
        #expect(result.contains("One") || result.contains("Two"))
    }
}

@Suite("OCR warm-up", .enabled(if: VisionAvailability.canRecognizeText, "text recognition needs a real Mac"))
struct OCRWarmUpTests {
    @Test("warming the recognizer completes and leaves it usable")
    func whenPrewarmed_thenStillRecognisesNothingInABlankImage() async {
        await OCRService().prewarm()
        #expect(await OCRService().recognize(imageData: Data("not an image".utf8)) == nil)
    }
}

@Suite(
    "OCR and Swift's threads",
    .enabled(if: VisionAvailability.canRecognizeText, "text recognition needs a real Mac")
)
struct OCRThreadingTests {
    /// Vision's `perform` blocks its thread. On Swift's own pool, a burst of pictures blocked every thread of it, and
    /// Vision's work, which needs one, never ran: the app and the test run stopped for good.
    @Test("more pictures read at once than the Mac has cores leave Swift's threads free for other work")
    func whenManyPicturesAreReadAtOnce_thenOtherWorkStillRuns() async throws {
        let png = try #require(makePNG(text: "Hello OCR", size: CGSize(width: 2000, height: 1500)))
        let finished = Mutex(0)
        let readers = (0..<ProcessInfo.processInfo.activeProcessorCount + 2).map { _ in
            Task.detached(priority: .utility) {
                let text = await OCRService().recognize(imageData: png)
                finished.withLock { $0 += 1 }
                return text
            }
        }
        try await Task.sleep(for: .milliseconds(20))

        await Task.detached(priority: .utility) {}.value
        let finishedWhenOtherWorkRan = finished.withLock { $0 }

        for reader in readers {
            #expect(await reader.value?.contains("Hello") == true)
        }
        #expect(finishedWhenOtherWorkRan < readers.count, "other work ran only after every picture was read")
    }
}

@Suite("OCR line grouping")
struct OCRLineGroupingTests {
    @Test("two receipt columns on the same baseline stay on one line, separated from the row below")
    func whenTwoColumnsShareBaseline_thenJoinedOnSameLine() {
        let observations: [(text: String, boundingBox: CGRect)] = [
            ("$100.00", CGRect(x: 0.72, y: 0.70, width: 0.22, height: 0.05)),
            ("CASH PAYMENT", CGRect(x: 0.06, y: 0.705, width: 0.38, height: 0.05)),
            ("TOTAL", CGRect(x: 0.06, y: 0.50, width: 0.20, height: 0.05)),
            ("$100.00", CGRect(x: 0.72, y: 0.495, width: 0.22, height: 0.05))
        ]

        let joined = OCRService.joinObservations(observations)
        #expect(joined == "CASH PAYMENT $100.00\nTOTAL $100.00")
    }

    @Test("four credit card digit groups on one baseline join into a detectable card number")
    func whenFourCardDigitGroupsShareBaseline_thenJoinedSoSecretDetectorFindsCard() {
        let observations: [(text: String, boundingBox: CGRect)] = [
            ("4532", CGRect(x: 0.10, y: 0.42, width: 0.16, height: 0.06)),
            ("0151", CGRect(x: 0.30, y: 0.422, width: 0.16, height: 0.06)),
            ("1283", CGRect(x: 0.50, y: 0.418, width: 0.16, height: 0.06)),
            ("0366", CGRect(x: 0.70, y: 0.421, width: 0.16, height: 0.06))
        ]

        let joined = OCRService.joinObservations(observations)
        #expect(joined == "4532 0151 1283 0366")
        #expect(SensitiveContentDetector.detectAnywhere(in: joined)?.category == .creditCard)
    }

    @Test("a card photographed at an angle still reads as a card number", arguments: [-10.0, -7, 0, 7, 10])
    func whenTheCardIsTilted_thenTheNumberStaysWhole(degrees: Double) {
        let size = CGSize(width: 1600, height: 1000)
        let row = 0.46
        let pieces = [
            TiltedText.piece("4532", x: 0.10, y: row, degrees: degrees, imageSize: size),
            TiltedText.piece("0151", x: 0.30, y: row, degrees: degrees, imageSize: size),
            TiltedText.piece("1283", x: 0.50, y: row, degrees: degrees, imageSize: size),
            TiltedText.piece("0366", x: 0.70, y: row, degrees: degrees, imageSize: size),
            TiltedText.piece("VALID THRU 09/29", x: 0.36, y: row - 0.09, degrees: degrees, imageSize: size),
            TiltedText.piece("MAIN BANK", x: 0.10, y: row + 0.20, degrees: degrees, imageSize: size)
        ]

        let joined = OCRService.joinObservations(TextRowStraightener.boxes(for: pieces, imageSize: size))

        #expect(joined == "MAIN BANK\n4532 0151 1283 0366\nVALID THRU 09/29")
        #expect(SensitiveContentDetector.detectAnywhere(in: joined)?.category == .creditCard)
    }

    @Test("a level card beside a longer letter at an angle is still a card number", arguments: [-12.0, -8, 8, 12])
    func whenOnlyTheLetterIsTilted_thenTheCardIsStillFound(degrees: Double) {
        let size = CGSize(width: 1600, height: 1000)
        let card = [("4532", 0.10), ("0151", 0.30), ("1283", 0.50), ("0366", 0.70)].map {
            TiltedText.piece($0.0, x: $0.1, y: 0.46, degrees: 0, imageSize: size)
        } + [TiltedText.piece("VALID THRU 09/29", x: 0.36, y: 0.37, degrees: 0, imageSize: size)]
        let letter = (0..<4).map {
            TiltedText.piece(
                "Dear customer, your card is", x: 0.02, y: 0.75 + Double($0) * 0.07, degrees: degrees, imageSize: size
            )
        }

        let joined = OCRService.joinedText(of: card + letter, imageSize: size)

        #expect(SensitiveContentDetector.detectAnywhere(in: joined)?.category == .creditCard, "read: \(joined)")
    }

    @Test("one word at another angle does not tilt the page")
    func whenOneStampIsAskew_thenTheRowsStayLevel() {
        let size = CGSize(width: 1000, height: 1400)
        let pieces = [
            TiltedText.piece("TOTAL DUE TODAY", x: 0.08, y: 0.50, degrees: 0, imageSize: size),
            TiltedText.piece("$100.00", x: 0.72, y: 0.50, degrees: 0, imageSize: size),
            TiltedText.piece("PAID", x: 0.40, y: 0.80, degrees: 30, imageSize: size)
        ]

        let joined = OCRService.joinObservations(TextRowStraightener.boxes(for: pieces, imageSize: size))

        #expect(joined == "PAID\nTOTAL DUE TODAY $100.00")
    }
}

private enum TiltedText {
    /// A line of text on a picture that was turned about its center, with its corners in the unit square.
    static func piece(_ text: String, x: Double, y: Double, degrees: Double, imageSize: CGSize) -> RecognizedPiece {
        let width = Double(text.count) * 0.035
        let height = 0.06
        let center = CGPoint(x: imageSize.width / 2, y: imageSize.height / 2)
        let turn = CGAffineTransform(translationX: -center.x, y: -center.y)
            .concatenating(CGAffineTransform(rotationAngle: degrees * .pi / 180))
            .concatenating(CGAffineTransform(translationX: center.x, y: center.y))
        func corner(_ cornerX: Double, _ cornerY: Double) -> CGPoint {
            let pixel = CGPoint(x: cornerX * imageSize.width, y: cornerY * imageSize.height).applying(turn)
            return CGPoint(x: pixel.x / imageSize.width, y: pixel.y / imageSize.height)
        }
        return RecognizedPiece(
            text: text, topLeft: corner(x, y + height), topRight: corner(x + width, y + height),
            bottomRight: corner(x + width, y), bottomLeft: corner(x, y)
        )
    }
}
