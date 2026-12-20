// SPDX-License-Identifier: MIT
import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PestoCore

@Suite("ImageDownsampler")
struct ImageDownsamplerTests {
    private func png(width: Int, height: Int) throws -> Data {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        return try #require(rep.representation(using: .png, properties: [:]))
    }

    private func size(of data: Data) throws -> (width: Int, height: Int) {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let props = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        return (props[kCGImagePropertyPixelWidth] as? Int ?? 0, props[kCGImagePropertyPixelHeight] as? Int ?? 0)
    }

    @Test("a PDF page is rendered to a thumbnail that fits, keeping the page's aspect ratio")
    func whenPDF_thenFirstPageRendered() throws {
        var box = CGRect(x: 0, y: 0, width: 600, height: 300)
        let output = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: output))
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.3, alpha: 1))
        context.fill(box)
        context.endPDFPage()
        context.closePDF()

        let thumbnail = try #require(ImageDownsampler.thumbnailPNG(from: output as Data, maxPixel: 200))

        let dimensions = try size(of: thumbnail)
        #expect(dimensions.width == 200)
        #expect(dimensions.height == 100)
    }

    @Test("a JPEG thumbnail fits its pixel size and its byte bound, or there is none")
    @MainActor
    func whenJPEG_thenItFitsBothBounds() throws {
        let noisy = try noise(width: 1600, height: 1200)

        let thumbnail = try #require(ImageDownsampler.thumbnailJPEG(from: noisy, maxPixel: 240, maxBytes: 24 * 1024))

        let dimensions = try size(of: thumbnail)
        #expect(dimensions.width == 240)
        #expect(dimensions.height == 180)
        #expect(thumbnail.count <= 24 * 1024)
        #expect(thumbnail.starts(with: [0xFF, 0xD8]))
        #expect(ImageDownsampler.thumbnailJPEG(from: noisy, maxPixel: 240, maxBytes: 200) == nil)
        #expect(ImageDownsampler.thumbnailJPEG(from: Data("not an image".utf8), maxPixel: 240, maxBytes: 1024) == nil)
    }

    @MainActor
    private func noise(width: Int, height: Int) throws -> Data {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 3,
            hasAlpha: false, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let bytes = try #require(rep.bitmapData)
        var generator = SystemRandomNumberGenerator()
        for index in 0..<(rep.bytesPerRow * height) {
            bytes[index] = UInt8.random(in: 0...255, using: &generator)
        }
        return try #require(rep.representation(using: .png, properties: [:]))
    }

    /// A logo on a clear ground; `noise` fills its opaque half with random pixels, which no PNG compresses.
    private func transparentLogo(side: Int, noise: Bool = false) throws -> Data {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        var generator = SystemRandomNumberGenerator()
        for row in 0..<side {
            for column in 0..<side / 2 {
                let shade = noise ? CGFloat.random(in: 0...1, using: &generator) : 0.4
                rep.setColor(NSColor(deviceRed: shade, green: 0.6, blue: 1 - shade, alpha: 1), atX: column, y: row)
            }
        }
        return try #require(rep.representation(using: .png, properties: [:]))
    }

    private func alpha(of data: Data, atX x: Int, y: Int) throws -> CGFloat {
        let rep = try #require(NSBitmapImageRep(data: data))
        return try #require(rep.colorAt(x: x, y: y)).alphaComponent
    }

    @Test("a transparent picture keeps its clear parts in a snapshot thumbnail, within the byte bound (ADR 0006)")
    func whenTransparent_thenThumbnailKeepsAlpha() throws {
        let thumbnail = try #require(
            ImageDownsampler.snapshotThumbnail(
                from: transparentLogo(side: 800), maxPixel: 240, maxBytes: 24 * 1024, keepsTransparency: true
            )
        )

        #expect(thumbnail.count <= 24 * 1024)
        #expect(try size(of: thumbnail).width == 240)
        #expect(try alpha(of: thumbnail, atX: 230, y: 10) == 0)
        #expect(try alpha(of: thumbnail, atX: 10, y: 10) == 1)
    }

    @Test("a transparent picture too busy for the bound is shrunk until it fits, and stays clear")
    func whenTransparentAndBusy_thenSmallerButStillClear() throws {
        let thumbnail = try #require(
            ImageDownsampler.snapshotThumbnail(
                from: transparentLogo(side: 800, noise: true), maxPixel: 240, maxBytes: 24 * 1024,
                keepsTransparency: true
            )
        )

        #expect(thumbnail.count <= 24 * 1024)
        let width = try size(of: thumbnail).width
        #expect(width < 240)
        #expect(try alpha(of: thumbnail, atX: width - 2, y: 2) == 0)
    }

    @Test("an opaque picture's snapshot thumbnail is the JPEG it always was")
    func whenOpaque_thenJPEG() throws {
        let logo = try transparentLogo(side: 800)
        let thumbnail = try #require(
            ImageDownsampler.snapshotThumbnail(from: logo, maxPixel: 240, maxBytes: 24 * 1024, keepsTransparency: false)
        )

        #expect(thumbnail == ImageDownsampler.thumbnailJPEG(from: logo, maxPixel: 240, maxBytes: 24 * 1024))
    }

    @Test("bytes that are neither an image nor a PDF give no thumbnail")
    func whenGarbage_thenNil() {
        #expect(ImageDownsampler.thumbnailPNG(from: Data("not an image".utf8), maxPixel: 100) == nil)
    }

    @Test("a large image is scaled so its longest side fits, keeping the aspect ratio")
    func whenLargeImage_thenScaledDownKeepingRatio() throws {
        let thumbnail = try #require(ImageDownsampler.thumbnailPNG(from: png(width: 2000, height: 1000), maxPixel: 400))

        let dimensions = try size(of: thumbnail)

        #expect(dimensions.width == 400)
        #expect(dimensions.height == 200)
    }

    @Test("the thumbnail is much smaller than a large original")
    func whenLargeImage_thenSmallerBytes() throws {
        let original = try png(width: 3000, height: 2000)

        let thumbnail = try #require(ImageDownsampler.thumbnailPNG(from: original, maxPixel: 300))

        #expect(thumbnail.count < original.count)
    }

    @Test("data that is not an image gives nil, not a crash")
    func whenNotAnImage_thenNil() {
        #expect(ImageDownsampler.thumbnailPNG(from: Data("nope".utf8), maxPixel: 100) == nil)
    }

    @Test(
        "a portrait photo stored sideways with EXIF orientation 6 is decoded upright by boundedPNG and pixelDimensions"
    )
    func whenRotatedImageUnderPixelCap_thenBoundedPNGAndDimensionsApplyEXIFOrientation() throws {
        let context = try #require(CGContext(
            data: nil, width: 120, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 120, height: 60))
        let rawImage = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            output, UTType.jpeg.identifier as CFString, 1, nil
        ))
        // EXIF 6 = 90° clockwise rotation: stored 120×60 landscape, displayed 60×120 portrait.
        CGImageDestinationAddImage(destination, rawImage, [kCGImagePropertyOrientation: 6] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        let rotatedJPEG = output as Data

        let dims = try #require(ImageDownsampler.pixelDimensions(of: rotatedJPEG))
        #expect(dims.width == 60)
        #expect(dims.height == 120)

        let bounded = try #require(ImageDownsampler.boundedPNG(from: rotatedJPEG))
        let decodedSize = try size(of: bounded)
        #expect(decodedSize.width == 60)
        #expect(decodedSize.height == 120)
    }
}

@Suite("Animated GIF downsizing")
struct AnimatedGIFDownsizingTests {
    /// A GIF of `frames` frames, `side` pixels square, each `delay` seconds long.
    private func gif(frames: Int, side: Int, delay: Double = 0.1) throws -> Data {
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            output,
            UTType.gif.identifier as CFString,
            frames,
            nil
        ))
        CGImageDestinationSetProperties(
            destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary
        )
        for index in 0..<frames {
            let context = try #require(CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.setFillColor(CGColor(red: Double(index % 255) / 255, green: 0.4, blue: 0.7, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            try CGImageDestinationAddImage(
                destination, #require(context.makeImage()),
                [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary
            )
        }
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    private func frameCount(_ data: Data) -> Int {
        CGImageSourceCreateWithData(data as CFData, nil).map(CGImageSourceGetCount) ?? 0
    }

    private func size(_ data: Data) -> (Int, Int) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return (0, 0) }
        return (props[kCGImagePropertyPixelWidth] as? Int ?? 0, props[kCGImagePropertyPixelHeight] as? Int ?? 0)
    }

    private func duration(_ data: Data) -> Double {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return 0 }
        return (0..<CGImageSourceGetCount(source)).reduce(0.0) { total, index in
            let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            return total +
                (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ??
                    gif?[kCGImagePropertyGIFDelayTime] as? Double ?? 0)
        }
    }

    @Test("a large GIF is scaled down and stays animated with every frame")
    func whenLarge_thenScaledAndStillAnimated() throws {
        let original = try gif(frames: 12, side: 400)
        let small = try #require(ImageDownsampler.animatedGIF(from: original, maxPixel: 100, maxFrames: 60))

        let (width, height) = size(small)
        #expect(max(width, height) <= 100 && min(width, height) > 0)
        #expect(frameCount(small) == 12)
        #expect(small.count < original.count)
    }

    @Test("a long GIF is thinned to the frame cap and keeps its total running time")
    func whenTooManyFrames_thenThinnedKeepingDuration() throws {
        let original = try gif(frames: 200, side: 64, delay: 0.05)
        let small = try #require(ImageDownsampler.animatedGIF(from: original, maxPixel: 64, maxFrames: 50))

        #expect(frameCount(small) <= 50)
        #expect(abs(duration(small) - duration(original)) < 1.0, "\(duration(small)) vs \(duration(original))")
    }

    @Test("a GIF already small enough keeps its frames")
    func whenSmall_thenUnchangedFrames() throws {
        let original = try gif(frames: 5, side: 32)
        let result = try #require(ImageDownsampler.animatedGIF(from: original, maxPixel: 480, maxFrames: 60))
        #expect(frameCount(result) == 5)
        #expect(size(result).0 == 32)
    }

    @Test("something that is not a GIF, or not an image, gives nothing")
    func whenNotAGIF_thenNil() {
        #expect(ImageDownsampler.animatedGIF(from: Data("hello".utf8), maxPixel: 100, maxFrames: 10) == nil)
    }

    private func animatedPNG(frames: Int, side: Int, delay: Double) throws -> Data {
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            output, UTType.png.identifier as CFString, frames, nil
        ))
        CGImageDestinationSetProperties(
            destination, [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGLoopCount: 0]] as CFDictionary
        )
        for index in 0..<frames {
            let context = try #require(CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.setFillColor(CGColor(red: Double(index) / Double(frames), green: 0.4, blue: 0.7, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            try CGImageDestinationAddImage(
                destination, #require(context.makeImage()),
                [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGDelayTime: delay]] as CFDictionary
            )
        }
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    @Test("a link picture that is animated but not a GIF (WebP, APNG) becomes a playing GIF")
    func whenAnimatedButNotGIF_thenGIFWithEveryFrame() throws {
        let original = try animatedPNG(frames: 8, side: 120, delay: 0.1)
        let result = try #require(ImageDownsampler.animatedGIF(from: original, maxPixel: 60, maxFrames: 60))

        #expect(result.isGIF)
        #expect(frameCount(result) == 8)
        #expect(abs(duration(result) - 0.8) < 0.1, "\(duration(result))")
    }

    @Test("a still picture is not turned into a GIF")
    func whenStillPicture_thenNil() throws {
        let still = try animatedPNG(frames: 1, side: 40, delay: 0.1)
        #expect(ImageDownsampler.animatedGIF(from: still, maxPixel: 60, maxFrames: 60) == nil)
    }

    @Test("a 65-frame GIF capped at 60 frames keeps 60 frames rather than halving to 33")
    func whenSlightlyOverMaxFrames_thenKeepsFullCapWithoutHalving() throws {
        let original = try gif(frames: 65, side: 40)
        let result = try #require(ImageDownsampler.animatedGIF(from: original, maxPixel: 40, maxFrames: 60))
        #expect(frameCount(result) == 60)
        #expect(abs(duration(result) - duration(original)) < 0.25)
    }
}
