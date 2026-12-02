// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PestoCore

@Suite("Picture signals")
struct PictureSignalsTests {
    /// A 400 × 300 picture. `clearShare` of its width, from the left, is fully transparent; the rest is opaque.
    private func picture(
        clearShare: Double = 0, alpha: Bool = true, type: UTType = .png, properties: [CFString: Any] = [:]
    ) throws
    -> Data {
        let width = 400
        let height = 300
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let info = alpha ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: space, bitmapInfo: info.rawValue
        ))
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.3, alpha: 1))
        let clearWidth = Int(Double(width) * clearShare)
        context.fill(CGRect(x: clearWidth, y: 0, width: width - clearWidth, height: height))
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        try #require(CGImageDestinationFinalize(destination))
        return output as Data
    }

    private func exif(_ fields: [CFString: Any]) -> [CFString: Any] {
        [kCGImagePropertyExifDictionary: fields]
    }

    @Test("a picture marked as a screenshot is a screen capture")
    func whenUserCommentSaysScreenshot_thenScreenCapture() throws {
        let data = try picture(properties: exif([kCGImagePropertyExifUserComment: "Screenshot"]))

        #expect(PictureSignalReader.read(imageData: data)?.kind == .screenCapture)
    }

    @Test("a picture with a camera's exposure is a photo")
    func whenExposureIsRecorded_thenPhoto() throws {
        let data = try picture(
            alpha: false, type: .jpeg,
            properties: exif([kCGImagePropertyExifFNumber: 1.8, kCGImagePropertyExifExposureTime: 0.01])
        )

        #expect(PictureSignalReader.read(imageData: data)?.kind == .photo)
    }

    @Test("a maker's name alone does not make a photo: image generators write one too")
    func whenOnlyAMakeIsRecorded_thenNoKind() throws {
        let data = try picture(
            alpha: false, type: .jpeg,
            properties: [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Ideogram AI"]]
        )

        #expect(PictureSignalReader.read(imageData: data)?.kind == nil)
    }

    @Test("a picture that says nothing has no kind")
    func whenNoMetadata_thenNoKind() throws {
        #expect(try PictureSignalReader.read(imageData: picture())?.kind == nil)
    }

    @Test("an opaque picture with an alpha channel is not transparent")
    func whenAlphaChannelIsOpaque_thenNotTransparent() throws {
        #expect(try PictureSignalReader.read(imageData: picture(clearShare: 0))?.hasTransparency == false)
    }

    @Test("a picture with a clear area is transparent")
    func whenAQuarterIsClear_thenTransparent() throws {
        #expect(try PictureSignalReader.read(imageData: picture(clearShare: 0.25))?.hasTransparency == true)
    }

    @Test("a sliver of clear edge (a rounded corner) does not count")
    func whenUnderTheShareIsClear_thenNotTransparent() throws {
        #expect(try PictureSignalReader.read(imageData: picture(clearShare: 0.01))?.hasTransparency == false)
    }

    @Test("a picture with no alpha channel is never transparent")
    func whenNoAlphaChannel_thenNotTransparent() throws {
        let data = try picture(clearShare: 0.5, alpha: false, type: .jpeg)

        #expect(PictureSignalReader.read(imageData: data)?.hasTransparency == false)
    }

    @Test("bytes that are not a picture give no signals")
    func whenNotAPicture_thenNil() {
        #expect(PictureSignalReader.read(imageData: Data("not a picture".utf8)) == nil)
    }

    @Test("a kind written by a later version reads as no kind, and the rest of the metadata still opens")
    func whenKindIsUnknown_thenDecodesAsNil() throws {
        let json = Data(#"{"tags":[],"customTitle":"Kept","pictureSignals":{"kind":"hologram","hasTransparency":true}}"#
            .utf8)

        let metadata = try JSONDecoder().decode(ItemMetadata.self, from: json)

        #expect(metadata.customTitle == "Kept")
        #expect(metadata.pictureSignals == PictureSignals(kind: nil, hasTransparency: true))
    }

    @Test("a screen capture is told by its app or by its own mark")
    func captureRule() {
        let marked = PictureSignals(kind: .screenCapture, hasTransparency: false)
        let photo = PictureSignals(kind: .photo, hasTransparency: false)

        #expect(ScreenCaptureApps.isCapture(sourceBundleID: "com.apple.screencaptureui", signals: nil))
        #expect(ScreenCaptureApps.isCapture(sourceBundleID: "com.apple.MobileSMS", signals: marked))
        #expect(!ScreenCaptureApps.isCapture(sourceBundleID: "com.apple.MobileSMS", signals: photo))
        #expect(!ScreenCaptureApps.isCapture(sourceBundleID: nil, signals: nil))
    }

    @Test("the hash, fingerprint and signals come from one call, and an interlaced PNG gets them too")
    func readingsCarryTheSignals() throws {
        let data = try picture(clearShare: 0.5, properties: exif([kCGImagePropertyExifUserComment: "Screenshot"]))
        let interlaced = try picture(
            clearShare: 0.5, properties: [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGInterlaceType: 1]]
        )

        let readings = PictureFingerprint.withCoarseHash(imageData: data)
        let interlacedReadings = PictureFingerprint.withCoarseHash(imageData: interlaced)

        #expect(readings.hash != nil)
        #expect(readings.signals == PictureSignals(kind: .screenCapture, hasTransparency: true))
        #expect(interlacedReadings.signals?.hasTransparency == true)
    }
}
