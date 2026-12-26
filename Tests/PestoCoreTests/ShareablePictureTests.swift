// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PestoCore

@Suite("The picture the keyboard copies")
struct ShareablePictureTests {
    private static let limit = 3 * 1024 * 1024

    @Test("a photo keeps its pixels and loses where and with what it was taken", arguments: [UTType.jpeg, .png])
    func whenAPhotoFits_thenOnlyItsMetadataGoes(type: UTType) throws {
        let photo = try Self.photo(width: 1200, height: 900, as: type, orientation: type == .jpeg ? 6 : 1)
        #expect(!ImageDownsampler.saysNothingAboutTheShot(photo))

        let copy = try #require(ImageDownsampler.shareablePicture(
            from: photo, maxBytes: Self.limit, keepsTransparency: false
        ))

        #expect(ImageDownsampler.saysNothingAboutTheShot(copy))
        #expect(copy.range(of: Data("Secret Camera".utf8)) == nil)
        #expect(copy.range(of: Data("GPSLatitude".utf8)) == nil)
        #expect(try Self.type(of: copy) == type.identifier)
        #expect(try #require(ImageDownsampler.pixelDimensions(of: copy))
            == #require(ImageDownsampler.pixelDimensions(of: photo)))
        #expect(try Self.pixels(copy) == Self.pixels(photo))
    }

    @Test("a PNG cut short is not copied chunk by chunk, and one with a prompt in it loses the prompt")
    func whenAPNGIsCleaned_thenOnlyTheDrawingChunksStay() throws {
        let png = try Self.photo(width: 40, height: 30, as: .png, orientation: 1)
        var prompt = Data([0, 0, 0, 13]) + Data("tEXtprompt".utf8) + Data([0]) + Data("a cat\u{1}".utf8)
        prompt.append(contentsOf: [1, 2, 3, 4])
        var withPrompt = png
        withPrompt.insert(contentsOf: prompt, at: 33)

        let clean = try #require(PNGChunks.drawingOnly(withPrompt))

        #expect(clean.range(of: Data("a cat".utf8)) == nil)
        #expect(try Self.pixels(clean) == Self.pixels(png))
        #expect(PNGChunks.drawingOnly(png.dropLast(20)) == nil)
        #expect(PNGChunks.drawingOnly(Data("GIF89a".utf8)) == nil)
    }

    @Test("a format other apps may not take becomes a JPEG at the same size")
    func whenThePictureIsHEIC_thenItIsAJPEG() throws {
        let photo = try Self.photo(width: 1200, height: 900, as: .heic, orientation: 6)

        let copy = try #require(ImageDownsampler.shareablePicture(
            from: photo, maxBytes: Self.limit, keepsTransparency: false
        ))

        #expect(try Self.type(of: copy) == UTType.jpeg.identifier)
        #expect(ImageDownsampler.saysNothingAboutTheShot(copy))
        #expect(try #require(ImageDownsampler.pixelDimensions(of: copy)) == (900, 1200))
    }

    @Test("a picture over the limit is made to fit, and a transparent one stays a PNG")
    func whenThePictureIsTooLarge_thenItIsMadeToFit() throws {
        let photo = try Self.photo(width: 1600, height: 1200, as: .png, orientation: 1)
        try #require(photo.count > 1024 * 1024)

        let opaque = try #require(ImageDownsampler.shareablePicture(
            from: photo, maxBytes: 1024 * 1024, keepsTransparency: false
        ))
        let transparent = ImageDownsampler.shareablePicture(from: photo, maxBytes: 4096, keepsTransparency: true)

        #expect(opaque.count <= 1024 * 1024)
        #expect(try Self.type(of: opaque) == UTType.jpeg.identifier)
        #expect(transparent == nil)
    }

    private static func type(of data: Data) throws -> String {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(CGImageSourceGetType(source)) as String
    }

    private static func pixels(_ data: Data) throws -> Data {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return try #require(image.dataProvider?.data) as Data
    }

    private static func photo(width: Int, height: Int, as type: UTType, orientation: Int) throws -> Data {
        var state: UInt32 = 7
        let bytes = (0..<(width * height * 4)).map { index -> UInt8 in
            if index % 4 == 3 { return 255 }
            state = state &* 1_664_525 &+ 1_013_904_223
            return UInt8(truncatingIfNeeded: (state >> 24) / 4 + UInt32(index / 4 % width * 180 / width))
        }
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let image = try #require(CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ))
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 32.08, kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 34.78, kCGImagePropertyGPSLongitudeRef: "E"
            ],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "Secret Camera", kCGImagePropertyTIFFModel: "Secret Camera 5"
            ],
            kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCity: "Secret City"]
        ] as [CFString: Any] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }
}
