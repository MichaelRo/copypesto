// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension ImageDownsampler {
    /// A picture any app takes, at most `maxBytes` and with no metadata (a photo's says where it was taken): a JPEG or
    /// PNG keeps its own pixels when it fits, anything else is encoded again, smaller only as far as it has to be.
    static func shareablePicture(from data: Data, maxBytes: Int, keepsTransparency: Bool) -> Data? {
        guard let source = imageSource(data) else { return nil }
        if data.count <= maxBytes, let clean = withoutMetadata(data, source), clean.count <= maxBytes { return clean }
        let type: UTType = keepsTransparency ? .png : .jpeg
        for side in [4096, 3072, 2048, 1024] {
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions(maxPixel: side)) else {
                return nil
            }
            if let encoded = encoded(image, as: type), encoded.count <= maxBytes { return encoded }
        }
        return nil
    }

    /// The same compressed pixels, saying at most which way is up. nil when that cannot be done, or when the picture is
    /// not a JPEG or a PNG with one frame.
    private static func withoutMetadata(_ data: Data, _ source: CGImageSource) -> Data? {
        guard let type = CGImageSourceGetType(source) as String?, CGImageSourceGetCount(source) == 1 else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = properties?[kCGImagePropertyOrientation] as? Int ?? 1
        let clean: Data? = switch type {
        case UTType.jpeg.identifier: jpegWithoutMetadata(source, orientation: orientation)
        case UTType.png.identifier where orientation == 1: PNGChunks.drawingOnly(data)
        default: nil
        }
        return clean.flatMap { saysNothingAboutTheShot($0) ? $0 : nil }
    }

    private static func jpegWithoutMetadata(_ source: CGImageSource, orientation: Int) -> Data? {
        let metadata = CGImageMetadataCreateMutable()
        if orientation != 1 {
            CGImageMetadataSetValueMatchingImageProperty(
                metadata, kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFOrientation, orientation as CFNumber
            )
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return nil }
        let options = [
            kCGImageDestinationMetadata: metadata, kCGImageDestinationMergeMetadata: false
        ] as [CFString: Any] as CFDictionary
        return CGImageDestinationCopyImageSource(destination, source, options, nil) ? output as Data : nil
    }

    static func saysNothingAboutTheShot(_ data: Data) -> Bool {
        guard let source = imageSource(data),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else
        {
            return false
        }
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        return properties[kCGImagePropertyGPSDictionary] == nil && properties[kCGImagePropertyIPTCDictionary] == nil
            && tiff[kCGImagePropertyTIFFModel] == nil && tiff[kCGImagePropertyTIFFMake] == nil
    }

    private static func encoded(_ image: CGImage, as type: UTType) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary
        )
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}
