// SPDX-License-Identifier: MIT
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import Synchronization
import UniformTypeIdentifiers

/// A finer look at a picture than the 8×8 hash, cheap enough to take at copy time (ADR 0077). It can only show that two
/// pictures differ, and only when both are PNG files read the same way: ImageIO scales the same pixels from another
/// container, interlacing or bit depth further apart than a few changed words are.
public struct PictureFingerprint: Codable, Equatable, Sendable {
    /// What decides how ImageIO scales the file, the system version included.
    let reading: Data
    /// SHA-256 of the picture scaled to at most `maxSide`.
    let pixels: Data

    static let maxSide = 512

    init?(reading: Data, pixels: Data) {
        guard !reading.isEmpty, !pixels.isEmpty else { return nil }
        self.reading = reading
        self.pixels = pixels
    }

    /// nil for anything but a PNG, and for a picture too large to be compared by its pixels at all. A lossy copy also
    /// counts as the same picture when it is merely close, which a fingerprint cannot tell, and a TIFF may be tiled or
    /// planar, which scales the same pixels differently and is not all announced.
    init?(imageSource source: CGImageSource) {
        let uncached = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let type = CGImageSourceGetType(source) as String?, type == UTType.png.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, uncached) as? [CFString: Any],
              let propWidth = properties[kCGImagePropertyPixelWidth] as? Int,
              let propHeight = properties[kCGImagePropertyPixelHeight] as? Int,
              propWidth > 0, propHeight > 0 else { return nil }
        let (propPixels, propOverflow) = propWidth.multipliedReportingOverflow(by: propHeight)
        guard !propOverflow, propPixels <= ImageDownsampler.maxDecodedPixels,
              let image = CGImageSourceCreateImageAtIndex(source, 0, uncached),
              image.width > 0, image.height > 0 else { return nil }
        let (decodedPixels, decodedOverflow) = image.width.multipliedReportingOverflow(by: image.height)
        guard !decodedOverflow, decodedPixels <= ImageDownsampler.maxDecodedPixels else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCache: false,
            kCGImageSourceThumbnailMaxPixelSize: Self.maxSide
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let pixels = PerceptualHasher.sRGBDigest(of: thumbnail) else { return nil }
        let layout = [
            ProcessInfo.processInfo.operatingSystemVersionString, type,
            "\(image.width)x\(image.height)", "\(image.bitsPerComponent)/\(image.bitsPerPixel)",
            "\(image.bitmapInfo.rawValue)", "\(image.colorSpace?.model.rawValue ?? -1)",
            "\(properties[kCGImagePropertyOrientation] as? Int ?? 1)",
            "\(Self.interlaceType(of: properties))"
        ].joined(separator: "|")
        var reading = SHA256()
        reading.update(data: Data(layout.utf8))
        if let profile = image.colorSpace?.copyICCData() { reading.update(data: profile as Data) }
        self.reading = Data(reading.finalize())
        self.pixels = pixels
    }

    init?(imageData: Data) {
        guard let source = Self.uncachedSource(imageData) else { return nil }
        self.init(imageSource: source)
    }

    /// The 8×8 hash, the fingerprint and the signals (ADR 0088) of one picture. Each is a pass over the whole file, so
    /// they run side by side and a copy waits for the slowest. An interlaced PNG runs them in turn, because passes at
    /// once hold its pixels several times. The caller is blocked, and no thread of Swift's pool is needed (ADR 0077).
    struct Readings {
        var hash: String?
        var fingerprint: PictureFingerprint?
        var signals: PictureSignals?

        var describesPicture: Bool {
            fingerprint != nil || signals != nil
        }

        func store(in metadata: inout ItemMetadata) {
            metadata.pictureFingerprint = fingerprint
            metadata.pictureSignals = signals
        }
    }

    static func withCoarseHash(imageData: Data, readingSignals: Bool = true) -> Readings {
        let properties = uncachedSource(imageData).flatMap {
            CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any]
        }
        guard interlaceType(of: properties) == 0 else {
            return Readings(
                hash: PerceptualHasher.hash(imageData: imageData),
                fingerprint: PictureFingerprint(imageData: imageData),
                signals: readingSignals ? PictureSignalReader.read(imageData: imageData) : nil
            )
        }
        let hash = Mutex<String?>(nil)
        let fingerprint = Mutex<PictureFingerprint?>(nil)
        let signals = Mutex<PictureSignals?>(nil)
        DispatchQueue.concurrentPerform(iterations: readingSignals ? 3 : 2) { pass in
            switch pass {
            case 0:
                let value = PerceptualHasher.hash(imageData: imageData)
                hash.withLock { $0 = value }
            case 1:
                let value = PictureFingerprint(imageData: imageData)
                fingerprint.withLock { $0 = value }
            default:
                let value = PictureSignalReader.read(imageData: imageData)
                signals.withLock { $0 = value }
            }
        }
        return Readings(
            hash: hash.withLock { $0 }, fingerprint: fingerprint.withLock { $0 }, signals: signals.withLock { $0 }
        )
    }

    static func withCoarseHashAsync(imageData: Data, readingSignals: Bool = true) async -> Readings {
        if MediaDecoding.current is InProcessMediaDecodeBackend {
            return withCoarseHash(imageData: imageData, readingSignals: readingSignals)
        }
        guard let probe = await MediaDecoding.current.ingestProbe(
            from: imageData, readingSignals: readingSignals
        ) else {
            return Readings()
        }
        let fingerprint: PictureFingerprint? = if let reading = probe.fingerprintReading,
                                                  let pixels = probe.fingerprintPixels
        {
            PictureFingerprint(reading: reading, pixels: pixels)
        } else {
            nil
        }
        return Readings(hash: probe.perceptualHash, fingerprint: fingerprint, signals: probe.signals)
    }

    public static func ingestProbeInProcess(from imageData: Data, readingSignals: Bool) -> MediaIngestProbe {
        let dims = ImageDownsampler.pixelDimensions(of: imageData)
        let readings = withCoarseHash(imageData: imageData, readingSignals: readingSignals)
        return MediaIngestProbe(
            pixelWidth: dims?.width,
            pixelHeight: dims?.height,
            perceptualHash: readings.hash,
            fingerprintReading: readings.fingerprint?.reading,
            fingerprintPixels: readings.fingerprint?.pixels,
            signals: readings.signals
        )
    }

    struct ProbedImage {
        let width: Int?
        let height: Int?
        let readings: Readings
    }

    static func ingestImage(
        _ data: Data, readingSignals: Bool
    ) async
    -> ProbedImage? {
        if MediaDecoding.current is InProcessMediaDecodeBackend {
            let dims = ImageDownsampler.pixelDimensions(of: data)
            return ProbedImage(
                width: dims?.width,
                height: dims?.height,
                readings: withCoarseHash(imageData: data, readingSignals: readingSignals)
            )
        }
        guard let probe = await MediaDecoding.current.ingestProbe(
            from: data, readingSignals: readingSignals
        ) else {
            return nil
        }
        let fingerprint: PictureFingerprint? = if let reading = probe.fingerprintReading,
                                                  let pixels = probe.fingerprintPixels
        {
            PictureFingerprint(reading: reading, pixels: pixels)
        } else {
            nil
        }
        let readings = Readings(hash: probe.perceptualHash, fingerprint: fingerprint, signals: probe.signals)
        return ProbedImage(width: probe.pixelWidth, height: probe.pixelHeight, readings: readings)
    }

    private static func uncachedSource(_ data: Data) -> CGImageSource? {
        CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    private static func interlaceType(of properties: [CFString: Any]?) -> Int {
        (properties?[kCGImagePropertyPNGDictionary] as? [CFString: Any])?[kCGImagePropertyPNGInterlaceType] as? Int ?? 0
    }

    /// True only when the two cannot hold the same pixels. False says nothing: compare the pixels.
    func rulesOut(_ other: PictureFingerprint) -> Bool {
        reading == other.reading && pixels != other.pixels
    }
}
