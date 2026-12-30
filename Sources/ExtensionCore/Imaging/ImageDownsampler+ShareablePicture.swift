// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension ImageDownsampler {
    private static func canonicalDragUTI(_ raw: String) -> String {
        switch raw.lowercased() {
        case "public.gif": UTType.gif.identifier
        case "public.webp": "org.webmproject.webp"
        case "public.jpg": UTType.jpeg.identifier
        default: raw.lowercased()
        }
    }

    /// Predicts the exported UTI for `dragExportPicture` so file-promise types and filenames match the written bytes.
    public static func dragExportFileUTI(storedUTI: String, stripMetadata: Bool) -> String {
        let canonical = canonicalDragUTI(storedUTI)
        guard stripMetadata else { return canonical }
        switch canonical {
        case UTType.jpeg.identifier, UTType.png.identifier,
             UTType.svg.identifier, UTType.pdf.identifier,
             UTType.gif.identifier:
            return canonical
        default:
            return UTType.png.identifier
        }
    }

    /// Prepares a picture for dragging out to another app. When `stripMetadata` is false, returns the original bytes
    /// and canonical UTI untouched. When true, strips camera, date, author, and GPS metadata from static bitmap photos
    /// (keeping JPEG and PNG pixels lossless whenever possible, and re-encoding HEIC/TIFF/static WebP as clean PNG)
    /// while leaving SVG, PDF, and GIF untouched. Fails closed (`nil`) if stripping cannot be guaranteed.
    public static func dragExportPicture(
        from data: Data, storedUTI: String, stripMetadata: Bool
    )
    -> (data: Data, uti: String)? {
        let canonical = canonicalDragUTI(storedUTI)
        guard stripMetadata else { return (data, canonical) }
        if canonical == UTType.svg.identifier || canonical == UTType.pdf.identifier
            || canonical == UTType.gif.identifier
        {
            return (data, canonical)
        }
        guard let source = imageSource(data) else { return nil }
        let frameCount = CGImageSourceGetCount(source)
        // Refuse animated WebP / APNG under strict metadata stripping rather than silently passing unstripped bytes or
        // corrupting the promised UTI. Static HEIC/TIFF may include auxiliary depth/gain frames and export frame 0.
        if frameCount > 1, canonical == UTType.png.identifier || canonical == "org.webmproject.webp" {
            return nil
        }
        let keepsTransparency = canonical != UTType.jpeg.identifier
        let cap = max(data.count * 2, 50_000_000)
        guard let clean = shareablePicture(from: data, maxBytes: cap, keepsTransparency: keepsTransparency),
              let cleanSource = imageSource(clean),
              let cleanUTI = CGImageSourceGetType(cleanSource) as String? else
        {
            return nil
        }
        let expectedUTI = dragExportFileUTI(storedUTI: canonical, stripMetadata: true)
        guard canonicalDragUTI(cleanUTI) == expectedUTI else { return nil }
        return (clean, expectedUTI)
    }

    /// A picture any app takes, at most `maxBytes` and with no metadata (a photo's says where it was taken): a JPEG or
    /// PNG keeps its own pixels when it fits, anything else is encoded again, smaller only as far as it has to be.
    public static func shareablePicture(from data: Data, maxBytes: Int, keepsTransparency: Bool) -> Data? {
        guard let source = imageSource(data) else { return nil }
        if let clean = withoutMetadata(data, source), clean.count <= maxBytes { return clean }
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
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = properties?[kCGImagePropertyOrientation] as? Int ?? 1
        let clean: Data? = switch CGImageSourceGetType(source) as String? {
        case UTType.jpeg.identifier: JPEGSegments.drawingOnly(data, orientation: orientation)
        case UTType.png.identifier where orientation == 1 && CGImageSourceGetCount(source) == 1:
            PNGChunks.drawingOnly(data)
        default: nil
        }
        return clean.flatMap { saysNothingAboutTheShot($0) ? $0 : nil }
    }

    /// Whether ImageIO finds nothing in the file but what draws it: no place, date, camera, author or caption.
    static func saysNothingAboutTheShot(_ data: Data) -> Bool {
        guard let source = imageSource(data),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else
        {
            return false
        }
        let about = [
            kCGImagePropertyGPSDictionary, kCGImagePropertyIPTCDictionary, kCGImagePropertyExifAuxDictionary,
            kCGImagePropertyMakerAppleDictionary, kCGImagePropertyMakerCanonDictionary,
            kCGImagePropertyMakerNikonDictionary
        ]
        return about.allSatisfy { properties[$0 as String] == nil } && drawingKeys.allSatisfy { dictionary, allowed in
            let found = properties[dictionary as String] as? [String: Any] ?? [:]
            return Set(found.keys).isSubset(of: allowed.map { $0 as String })
        }
    }

    private static var drawingKeys: [(CFString, [CFString])] {
        [
            (kCGImagePropertyExifDictionary, [
                kCGImagePropertyExifPixelXDimension, kCGImagePropertyExifPixelYDimension,
                kCGImagePropertyExifColorSpace, kCGImagePropertyExifVersion, kCGImagePropertyExifFlashPixVersion,
                kCGImagePropertyExifComponentsConfiguration, kCGImagePropertyExifGamma
            ]),
            (kCGImagePropertyTIFFDictionary, [
                kCGImagePropertyTIFFOrientation, kCGImagePropertyTIFFXResolution, kCGImagePropertyTIFFYResolution,
                kCGImagePropertyTIFFResolutionUnit, kCGImagePropertyTIFFPhotometricInterpretation
            ]),
            (kCGImagePropertyPNGDictionary, [
                kCGImagePropertyPNGGamma, kCGImagePropertyPNGChromaticities, kCGImagePropertyPNGInterlaceType,
                kCGImagePropertyPNGsRGBIntent, kCGImagePropertyPNGXPixelsPerMeter, kCGImagePropertyPNGYPixelsPerMeter,
                kCGImagePropertyPNGPixelsAspectRatio
            ])
        ]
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
