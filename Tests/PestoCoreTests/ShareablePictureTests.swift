// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PestoCore
@testable import PestoExtensionCore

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
        for secret in ["Secret", "2026:12:24", "Exif\0\0II"] {
            #expect(copy.range(of: Data(secret.utf8)) == nil, "\(secret)")
        }
        #expect(copy.range(of: Data("GPSLatitude".utf8)) == nil)
        #expect(try Self.type(of: copy) == type.identifier)
        #expect(try #require(ImageDownsampler.pixelDimensions(of: copy))
            == #require(ImageDownsampler.pixelDimensions(of: photo)))
        #expect(try Self.pixels(copy) == Self.pixels(photo))
    }

    @Test("what follows the end of a JPEG, a second photo or a motion photo's video, is not copied", arguments: [1, 6])
    func whenSomethingFollowsAJPEG_thenItIsLeftOut(orientation: Int) throws {
        let alone = try Self.photo(width: 320, height: 240, as: .jpeg, orientation: orientation)
        let second = try Self.photo(width: 64, height: 48, as: .jpeg, orientation: 1)
        let video = Data("ftypmp42 Secret Place".utf8) + Data(repeating: 7, count: 4_000_000)
        let expected = try #require(JPEGSegments.drawingOnly(alone, orientation: orientation))

        for trailer in [second, video] {
            let copy = try #require(ImageDownsampler.shareablePicture(
                from: alone + trailer, maxBytes: Self.limit, keepsTransparency: false
            ))
            #expect(copy == expected)
            #expect(copy.suffix(2) == Data([0xFF, 0xD9]))
        }
        #expect(expected.range(of: Data("Secret".utf8)) == nil)
        #expect(try #require(ImageDownsampler.pixelDimensions(of: expected))
            == #require(ImageDownsampler.pixelDimensions(of: alone)))
    }

    @Test("a JPEG keeps its color profile, and loses its comment, its thumbnail and segments nobody asked for")
    func whenAJPEGIsCleaned_thenOnlyDrawingSegmentsStay() throws {
        let jpeg = try Self.photo(width: 64, height: 48, as: .jpeg, orientation: 1)
        func segment(_ marker: UInt8, _ payload: Data) -> Data {
            let length = payload.count + 2
            return Data([0xFF, marker, UInt8(length >> 8), UInt8(length & 0xFF)]) + payload
        }
        let profile = segment(0xE2, Data("ICC_PROFILE\0\u{1}\u{1}test".utf8))
        let others = segment(0xFE, Data("Secret comment".utf8)) + segment(0xE2, Data("MPF\0Secret index".utf8))
            + segment(0xE0, Data("JFXX\0Secret thumbnail".utf8)) + segment(0xEB, Data("Secret vendor".utf8))
        let jfif = segment(0xE0, Data("JFIF\0".utf8) + Data([1, 1, 0, 0, 72, 0, 72, 1, 1, 9, 9, 9]))
        var dressed = jpeg
        dressed.insert(contentsOf: jfif + others + profile, at: 2)

        let clean = try #require(JPEGSegments.drawingOnly(dressed, orientation: 1))

        #expect(clean.range(of: Data("Secret".utf8)) == nil)
        #expect(clean.range(of: profile) != nil)
        #expect(clean.range(of: segment(0xE0, Data("JFIF\0".utf8) + Data([1, 1, 0, 0, 72, 0, 72, 0, 0]))) != nil)
        #expect(JPEGSegments.drawingOnly(jpeg.dropLast(2), orientation: 1) == nil)
        #expect(JPEGSegments.drawingOnly(Data([0xFF, 0xD8, 0xFF, 0xE1, 0xFF, 0xFF, 0, 0]), orientation: 1) == nil)
        #expect(JPEGSegments.drawingOnly(Data("GIF89a".utf8), orientation: 1) == nil)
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
        let secret = Data("Secret".utf8)
        let longEnd = png.dropLast(12) + Data([0, 0, 0, 6]) + Data("IEND".utf8) + secret + Data([1, 2, 3, 4])
        #expect(PNGChunks.drawingOnly(Data(longEnd)) == PNGChunks.drawingOnly(png))
        var longIntent = png
        longIntent.insert(contentsOf: Data([0, 0, 0, 6]) + Data("sRGB".utf8) + secret + Data([1, 2, 3, 4]), at: 33)
        #expect(try #require(PNGChunks.drawingOnly(longIntent)).range(of: secret) == nil)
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
                kCGImagePropertyTIFFMake: "Secret Camera", kCGImagePropertyTIFFModel: "Secret Camera 5",
                kCGImagePropertyTIFFArtist: "Secret Artist"
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2026:12:24 18:30:00",
                kCGImagePropertyExifLensModel: "Secret Lens", kCGImagePropertyExifBodySerialNumber: "Secret Serial"
            ],
            kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCity: "Secret City"]
        ] as [CFString: Any] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }
}
