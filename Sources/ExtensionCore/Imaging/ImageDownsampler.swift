// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImageDownsampler {
    public static func pixelDimensions(of data: Data) -> (width: Int, height: Int)? {
        guard let source = imageSource(data),
              let properties = CGImageSourceCopyPropertiesAtIndex(
                  source, 0, [kCGImageSourceShouldCache: false] as CFDictionary
              ) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        return (5...8).contains(orientation) ? (height, width) : (width, height)
    }

    /// The most pixels anything decodes at full size: a full 6K screen (6016 x 3384). A decoded picture costs 4 bytes
    /// a pixel and the readers on top of it (text recognition, the duplicate check) roughly 8 more, which holds one
    /// decode near 300 MB; a flat 400-megapixel PNG is 7 MB on disk and took 3.9 GB. See ADR 0006.
    public static let maxDecodedPixels = 24 * 1_048_576

    /// The first image of `source`, decoded upright (honoring EXIF orientation) at full size, or scaled down to
    /// `maxDecodedPixels` when it is larger.
    public static func boundedImage(from source: CGImageSource) -> CGImage? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(
            source, 0, [kCGImageSourceShouldCache: false] as CFDictionary
        ) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            width > 0, height > 0 else { return nil }
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let (pixelCount, overflow) = width.multipliedReportingOverflow(by: height)
        let fitsPixelCap = !overflow && pixelCount <= maxDecodedPixels
        if fitsPixelCap, orientation == 1 {
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        let maxSide: Int = if fitsPixelCap {
            max(width, height)
        } else {
            Int(Double(max(width, height)) * (Double(maxDecodedPixels) / (Double(width) * Double(height))).squareRoot())
        }
        let options = thumbnailOptions(maxPixel: max(1, maxSide))
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }

    /// Decodes a trusted app-icon PNG eagerly to a `CGImage` so AppKit never decodes lazily during scroll.
    public static func decodeTrustedPNG(_ data: Data) -> CGImage? {
        guard let source = imageSource(data) else { return nil }
        return CGImageSourceCreateImageAtIndex(
            source,
            0,
            [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        )
    }

    /// Decodes straight to a downsampled `CGImage` without materializing the full-resolution bitmap or round-tripping
    /// through PNG encoding (used by in-process iOS thumbnails).
    public static func thumbnailCGImage(from data: Data, maxPixel: Int) -> CGImage? {
        if data.starts(with: Data("%PDF".utf8)) { return pdfThumbnailCGImage(from: data, maxPixel: maxPixel) }
        guard let source = imageSource(data) else { return nil }
        let options = thumbnailOptions(maxPixel: maxPixel)
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }

    /// Decodes straight to the target size, never materialising the full-resolution bitmap the way `NSImage(data:)`
    /// does.
    public static func thumbnailPNG(from data: Data, maxPixel: Int) -> Data? {
        guard let image = thumbnailCGImage(from: data, maxPixel: maxPixel) else { return nil }
        return encoded(image, as: .png)
    }

    /// Pre-renders a tiny darkened ambient backdrop bitmap (memory-only, derived from an already-sanitized thumbnail)
    /// so `.fit` picture cards avoid per-frame live GPU `.blur(radius: 14)` passes while scrolling.
    public static func ambientBackdrop(from image: CGImage, maxSide: Int = 12) -> CGImage? {
        let side = max(4, min(maxSide, 24))
        let srcW = max(1, image.width)
        let srcH = max(1, image.height)
        let width: Int
        let height: Int
        if srcW >= srcH {
            width = side
            height = max(4, Int((Double(srcH) * Double(side) / Double(srcW)).rounded()))
        } else {
            height = side
            width = max(4, Int((Double(srcW) * Double(side) / Double(srcH)).rounded()))
        }
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .medium
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.draw(image, in: rect)
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.35))
        context.fill(rect)
        return context.makeImage()
    }

    /// The thumbnail a widget or keyboard snapshot carries: a JPEG, or for a transparent picture (ADR 0006) a PNG that
    /// keeps its clear parts, made smaller until it fits `maxBytes`. A JPEG has no alpha, and its clear parts would be
    /// drawn black.
    public static func snapshotThumbnail(from data: Data, maxPixel: Int, maxBytes: Int, keepsTransparency: Bool)
        -> Data?
    {
        guard keepsTransparency else { return thumbnailJPEG(from: data, maxPixel: maxPixel, maxBytes: maxBytes) }
        for side in [maxPixel, maxPixel * 3 / 4, maxPixel / 2, maxPixel / 3] where side > 0 {
            guard let png = thumbnailPNG(from: data, maxPixel: side) else { return nil }
            if png.count <= maxBytes { return png }
        }
        return nil
    }

    /// A small JPEG of the first image, at most `maxPixel` on its longer side and `maxBytes` long: the quality steps
    /// down until it fits, and there is none when even the lowest does not. Transparency is lost.
    public static func thumbnailJPEG(from data: Data, maxPixel: Int, maxBytes: Int) -> Data? {
        guard let source = imageSource(data) else { return nil }
        let options = thumbnailOptions(maxPixel: maxPixel)
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        for quality in [0.75, 0.55, 0.35] {
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(
                output, UTType.jpeg.identifier as CFString, 1, nil
            ) else { return nil }
            let properties = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
            CGImageDestinationAddImage(destination, image, properties)
            guard CGImageDestinationFinalize(destination) else { return nil }
            if output.length <= maxBytes { return output as Data }
        }
        return nil
    }

    /// As `thumbnailPNG(from:maxPixel:)`, reading the file as ImageIO needs it rather than loading it whole: what the
    /// share extension uses, under its memory limit, for a picture too large or in a format ingest does not store.
    public static func thumbnailPNG(contentsOf url: URL, maxPixel: Int) -> Data? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        let options = thumbnailOptions(maxPixel: maxPixel)
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return encoded(image, as: .png)
    }

    public static let maxPDFBytes = 16 * 1024 * 1024

    /// The first page of a PDF, scaled to fit `maxPixel`. ImageIO does not read PDF, so the page is drawn directly.
    private static func pdfThumbnailCGImage(from data: Data, maxPixel: Int) -> CGImage? {
        let clampedMaxPixel = max(1, min(maxPixel, 4096))
        guard data.count <= maxPDFBytes,
              let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider),
              let page = document.page(at: 1) else { return nil }
        let box = page.getBoxRect(.cropBox)
        guard !box.isNull, !box.isInfinite,
              box.width.isFinite, box.height.isFinite,
              box.width > 0, box.height > 0 else { return nil }
        let scale = CGFloat(clampedMaxPixel) / max(box.width, box.height)
        guard scale.isFinite, scale > 0 else { return nil }
        let width = max(1, min(clampedMaxPixel, Int((box.width * scale).rounded())))
        let height = max(1, min(clampedMaxPixel, Int((box.height * scale).rounded())))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.drawPDFPage(page)
        return context.makeImage()
    }

    /// A smaller GIF for showing on a card: every frame scaled to `maxPixel`, and at most `maxFrames` of them (frames
    /// are dropped evenly and their time added to the frame kept, so it runs as long as the original). The original is
    /// never touched; this is only what the shelf plays. Animated WebP and PNG, which is what sites such as GIPHY send
    /// as their link picture, come out as GIFs because `NSImageView` only plays those. Nil for anything that is not
    /// a GIF or has a single frame.
    public static func animatedGIF(from data: Data, maxPixel: Int, maxFrames: Int) -> Data? {
        guard let source = imageSource(data) else { return nil }
        return encodeAnimatedGIF(from: source, maxPixel: maxPixel, maxFrames: maxFrames)
    }

    /// Opens the source container once and re-encodes into the first `(maxPixel, maxFrames)` tier whose GIF output fits
    /// within `maxBytes`, avoiding repeated container parsing and large IPC transfers when stepping down oversized
    /// GIFs.
    public static func boundedAnimatedGIF(
        from data: Data,
        maxBytes: Int,
        tiers: [(maxPixel: Int, maxFrames: Int)]
    )
    -> Data? {
        guard maxBytes > 0, !tiers.isEmpty, let source = imageSource(data) else { return nil }
        for tier in tiers {
            guard let encoded = encodeAnimatedGIF(
                from: source, maxPixel: tier.maxPixel, maxFrames: tier.maxFrames
            ) else { return nil }
            if encoded.count <= maxBytes {
                return encoded
            }
        }
        return nil
    }

    private static func encodeAnimatedGIF(from source: CGImageSource, maxPixel: Int, maxFrames: Int) -> Data? {
        let total = CGImageSourceGetCount(source)
        let isGIF = CGImageSourceGetType(source) as String? == UTType.gif.identifier
        guard total > 0, total <= 2000, isGIF || total > 1 else { return nil }
        let limit = max(1, maxFrames)
        let kept: [Int] = if total <= limit {
            Array(0..<total)
        } else {
            (0..<limit).map { ($0 * total) / limit }
        }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output,
            UTType.gif.identifier as CFString,
            kept.count,
            nil
        ) else { return nil }
        CGImageDestinationSetProperties(
            destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary
        )
        let options = thumbnailOptions(maxPixel: maxPixel)
        var written = 0
        for position in kept.indices {
            let index = kept[position]
            let nextIndex = position + 1 < kept.count ? kept[position + 1] : total
            // A frame that will not decode is skipped; the rest still play.
            guard let frame = CGImageSourceCreateThumbnailAtIndex(source, index, options) else { continue }
            let delay = (index..<nextIndex).reduce(0.0) { $0 + frameDelay(source, index: $1) }
            CGImageDestinationAddImage(
                destination, frame,
                [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: max(0.02, delay)]] as CFDictionary
            )
            written += 1
        }
        return written > 0 && CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    private struct DelayKeys {
        let dictionary: CFString
        let unclamped: CFString
        let clamped: CFString
    }

    private static var delayKeys: [DelayKeys] {
        [
            DelayKeys(
                dictionary: kCGImagePropertyGIFDictionary,
                unclamped: kCGImagePropertyGIFUnclampedDelayTime, clamped: kCGImagePropertyGIFDelayTime
            ),
            DelayKeys(
                dictionary: kCGImagePropertyWebPDictionary,
                unclamped: kCGImagePropertyWebPUnclampedDelayTime, clamped: kCGImagePropertyWebPDelayTime
            ),
            DelayKeys(
                dictionary: kCGImagePropertyPNGDictionary,
                unclamped: kCGImagePropertyAPNGUnclampedDelayTime, clamped: kCGImagePropertyAPNGDelayTime
            )
        ]
    }

    public static func opensAsPDF(_ data: Data, maxBytes: Int = maxPDFBytes) -> Bool {
        guard data.count <= maxBytes,
              let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider) else
        {
            return false
        }
        return document.numberOfPages > 0 && !document.isEncrypted
    }

    /// Decodes the first frame within `maxDecodedPixels` (or `maxPixel` when positive) and encodes it as PNG so callers
    /// (OCR, barcode detection, perceptual digest) never parse raw untrusted containers directly.
    public static func boundedPNG(from data: Data, maxPixel: Int = 0) -> Data? {
        guard let source = imageSource(data) else { return nil }
        let image: CGImage?
        if maxPixel > 0 {
            let options = thumbnailOptions(maxPixel: maxPixel)
            image = CGImageSourceCreateThumbnailAtIndex(source, 0, options)
        } else {
            image = boundedImage(from: source)
        }
        guard let image else { return nil }
        return encoded(image, as: .png)
    }

    /// Encodes an already-sanitized PNG produced by `boundedPNG` into uncompressed TIFF for Cocoa pasteboards.
    public static func tiffFromSanitizedPNG(_ pngData: Data) -> Data? {
        guard let source = imageSource(pngData),
              let image = boundedImage(from: source) else { return nil }
        return encoded(image, as: .tiff)
    }

    /// Extracts up to `maxFrames` frames as bounded PNG thumbnails for content screening.
    public static func screeningFrames(from data: Data, maxPixel: Int, maxFrames: Int) -> [Data]? {
        let uncached = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, uncached),
              CGImageSourceGetStatus(source) == .statusComplete else { return nil }
        let count = CGImageSourceGetCount(source)
        guard (1...maxFrames).contains(count) else { return nil }
        let options = thumbnailOptions(maxPixel: maxPixel)
        var frames: [Data] = []
        frames.reserveCapacity(count)
        for index in 0..<count {
            guard let frame = CGImageSourceCreateThumbnailAtIndex(source, index, options) else {
                return nil
            }
            guard let png = encoded(frame, as: .png) else { return nil }
            frames.append(png)
        }
        return frames
    }

    static func imageSource(_ data: Data) -> CGImageSource? {
        CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    static func thumbnailOptions(maxPixel: Int) -> CFDictionary {
        [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ] as [CFString: Any] as CFDictionary
    }

    private static func encoded(_ image: CGImage, as type: UTType) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, type.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    private static func frameDelay(_ source: CGImageSource, index: Int) -> Double {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        for keys in delayKeys {
            guard let dictionary = properties?[keys.dictionary] as? [CFString: Any] else { continue }
            let unclamped = dictionary[keys.unclamped] as? Double ?? 0
            if unclamped > 0 { return unclamped }
            if let delay = dictionary[keys.clamped] as? Double { return delay }
        }
        return 0.1
    }
}
