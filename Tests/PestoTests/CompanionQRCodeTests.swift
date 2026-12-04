// SPDX-License-Identifier: MIT
import AppKit
import CoreImage
import PestoCore
import Testing
@testable import Pesto

@Suite("The QR code that opens the iPhone app's listing on a phone (ADR 0106)")
@MainActor
struct CompanionQRCodeTests {
    private func read(_ image: CGImage) throws -> [String] {
        let detector = try #require(CIDetector(
            ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ))
        return detector.features(in: CIImage(cgImage: image)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    }

    /// The drawing scaled down to one pixel a point, about what a camera across a desk gets.
    private func shrunk(_ image: CGImage, to pixels: Int) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        return try #require(context.makeImage())
    }

    @Test("the code a phone's camera reads is the App Store link, with the jar on it, sharp and shrunk")
    func whenTheCodeIsRead_thenItIsTheAppStoreLink() throws {
        let image = try #require(CompanionQRCode.image(for: CompanionApps.iPhoneAppStore, side: 188))
        #expect(image.size == CGSize(width: 188, height: 188))
        let drawn = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let link = CompanionApps.iPhoneAppStore.absoluteString
        #expect(try read(drawn) == [link])
        #expect(try read(shrunk(drawn, to: 188)) == [link])
    }

    @Test("the popover's every redraw reuses one drawing per link and size, never a new Core Image context")
    func whenTheCodeIsAskedAgain_thenTheSameDrawingIsReturned() throws {
        let first = try #require(CompanionQRCode.image(for: CompanionApps.iPhoneAppStore, side: 188))
        let again = try #require(CompanionQRCode.image(for: CompanionApps.iPhoneAppStore, side: 188))
        let larger = try #require(CompanionQRCode.image(for: CompanionApps.iPhoneAppStore, side: 200))
        let other = try #require(CompanionQRCode.image(for: CompanionApps.macDownload, side: 188))
        #expect(first === again)
        #expect(first !== larger && first !== other)
    }

    @Test("the matrix has the three position squares where a QR code keeps them")
    func whenTheMatrixIsRead_thenItsCornersAreFinderSquares() throws {
        let matrix = try #require(QRMatrix(message: Data(CompanionApps.iPhoneAppStore.absoluteString.utf8)))
        let far = matrix.count - 7
        for (row, column) in [(0, 0), (0, far), (far, 0)] {
            #expect(matrix.isDark(row: row, column: column) && matrix.isDark(row: row + 6, column: column + 6))
            #expect(!matrix.isDark(row: row + 1, column: column + 1) && matrix.isDark(row: row + 3, column: column + 3))
        }
        #expect(!matrix.isDark(row: far + 1, column: far + 1) || !matrix.isDark(row: far, column: far + 6))
    }
}
