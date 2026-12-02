// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO

/// Reads `PictureSignals` from a picture's file (ADR 0088).
///
/// macOS and iOS write `UserComment = "Screenshot"` into every screenshot they save, and a camera records its exposure.
/// A maker's name alone is not enough: an image generator writes one too ("Ideogram AI"). Every macOS screenshot also
/// declares an alpha channel while being opaque, so transparency is measured on a small decoded copy.
public enum PictureSignalReader {
    static let sampleSide = 32
    /// How much of the picture is see-through, summed over the samples (a half-clear sample counts half), that makes
    /// it transparent. Measured as coverage so a thin clear edge, which a small sample smears across a whole column,
    /// still counts as thin; a rounded corner stays under it.
    static let transparentShare = 0.02

    public static func read(imageData: Data) -> PictureSignals? {
        guard let source = CGImageSourceCreateWithData(
            imageData as CFData, [kCGImageSourceShouldCache: false] as CFDictionary
        ) else { return nil }
        return read(source: source)
    }

    static func read(source: CGImageSource) -> PictureSignals? {
        guard CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(
                  source, 0, [kCGImageSourceShouldCache: false] as CFDictionary
              ) as? [CFString: Any] else { return nil }
        let hasAlpha = properties[kCGImagePropertyHasAlpha] as? Bool ?? false
        return PictureSignals(kind: kind(of: properties), hasTransparency: hasAlpha && isTransparent(source))
    }

    static func kind(of properties: [CFString: Any]) -> PictureSignals.Kind? {
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let comment = (exif[kCGImagePropertyExifUserComment] as? String)?.trimmingCharacters(in: .whitespaces)
        if comment?.caseInsensitiveCompare("Screenshot") == .orderedSame { return .screenCapture }
        let optics = [
            kCGImagePropertyExifExposureTime, kCGImagePropertyExifFNumber, kCGImagePropertyExifLensModel
        ]
        return optics.contains { exif[$0] != nil } ? .photo : nil
    }

    private static func isTransparent(_ source: CGImageSource) -> Bool {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCache: false,
            kCGImageSourceThumbnailMaxPixelSize: sampleSide
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return false }
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return false }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return false }
        let clear = stride(from: 3, to: pixels.count, by: 4).reduce(0) { $0 + (255 - Int(pixels[$1])) }
        return Double(clear) / Double(255 * width * height) >= transparentShare
    }
}
