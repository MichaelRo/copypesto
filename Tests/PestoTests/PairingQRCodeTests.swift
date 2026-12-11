// SPDX-License-Identifier: MIT
import AppKit
import CoreImage
import PestoCore
import Testing
@testable import Pesto

@Suite("The pairing code drawn in Pesto's style: it reads back, in light and dark (ADR 0121)")
@MainActor
struct PairingQRCodeTests {
    private let payload = "PESTO-PAIR:1:" + String(repeating: "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789-_", count: 4)

    private func read(_ image: CGImage) throws -> [String] {
        let detector = try #require(CIDetector(
            ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ))
        return detector.features(in: CIImage(cgImage: image)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    }

    private func shrunk(_ image: CGImage, to pixels: Int) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        return try #require(context.makeImage())
    }

    @Test(
        "light and dark, sharp and at one pixel a point, the code reads back as the payload",
        arguments: [false, true]
    )
    func whenTheCodeIsRead_thenItIsThePayload(dark: Bool) throws {
        let image = try #require(PestoQRCode.image(
            message: Data(payload.utf8), side: PairingCodeImage.side, scale: 3, dark: dark, jar: nil
        ))
        #expect(try read(image) == [payload])
        #expect(try read(shrunk(image, to: Int(PairingCodeImage.side))) == [payload])
    }

    @Test("the dots stay at least 7:1 against the card in both appearances")
    func whenTheColorsAreMeasured_thenTheContrastHolds() {
        #expect(PestoQRCode.contrast(dark: false) >= 7)
        #expect(PestoQRCode.contrast(dark: true) >= 7)
    }

    @Test("the quiet zone is at least four modules and the jar covers at most a fifth of the code")
    func whenTheLayoutIsMeasured_thenTheQuietZoneAndJarFit() throws {
        let matrix = try #require(QRMatrix(message: Data(payload.utf8)))
        let layout = PestoQRCode.Layout(count: matrix.count, side: PairingCodeImage.side)
        #expect(layout.margin / layout.module >= 4)
        let jarArea = Double(layout.logoModules * layout.logoModules)
        #expect(jarArea / Double(matrix.count * matrix.count) <= 0.2)
    }

    @Test("the companion link still draws through the same code, unchanged in size")
    func whenTheCompanionCodeIsDrawn_thenItStillReads() throws {
        let image = try #require(CompanionQRCode.image(for: CompanionApps.iPhoneAppStore, side: 188))
        #expect(image.size == CGSize(width: 188, height: 188))
    }

    @Test("the countdown's spoken minutes round up and never say zero while the code lives")
    func whenSecondsRemain_thenTheSpokenMinutesRoundUp() {
        #expect(PairingCountdown.minutesLeft(300) == 5)
        #expect(PairingCountdown.minutesLeft(241) == 5)
        #expect(PairingCountdown.minutesLeft(240) == 4)
        #expect(PairingCountdown.minutesLeft(1) == 1)
        #expect(PairingCountdown.minutesLeft(0) == 1)
    }
}
