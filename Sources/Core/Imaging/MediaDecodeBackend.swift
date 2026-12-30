// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO
import Synchronization
import UniformTypeIdentifiers

public struct MediaIngestProbe: Codable, Sendable {
    public let pixelWidth: Int?
    public let pixelHeight: Int?
    public let perceptualHash: String?
    public let fingerprintReading: Data?
    public let fingerprintPixels: Data?
    public let signals: PictureSignals?

    public init(
        pixelWidth: Int?,
        pixelHeight: Int?,
        perceptualHash: String?,
        fingerprintReading: Data?,
        fingerprintPixels: Data?,
        signals: PictureSignals?
    ) {
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.perceptualHash = perceptualHash
        self.fingerprintReading = fingerprintReading
        self.fingerprintPixels = fingerprintPixels
        self.signals = signals
    }
}

public protocol MediaDecodeBackend: Sendable {
    /// True when pictures are decoded in this process, so work done once there need not be asked for again.
    var decodesInProcess: Bool { get }
    func thumbnailPNG(from data: Data, maxPixel: Int) async -> Data?
    func thumbnailJPEG(from data: Data, maxPixel: Int, maxBytes: Int) async -> Data?
    func snapshotThumbnail(from data: Data, maxPixel: Int, maxBytes: Int, keepsTransparency: Bool) async -> Data?
    func animatedGIF(from data: Data, maxPixel: Int, maxFrames: Int) async -> Data?
    func boundedAnimatedGIF(
        from data: Data, maxBytes: Int, tiers: [(maxPixel: Int, maxFrames: Int)]
    ) async
        -> Data?
    func svgThumbnailPNG(from data: Data, maxPixel: Int) async -> Data?
    func pixelDimensions(of data: Data) async -> (width: Int, height: Int)?
    func opensAsPDF(_ data: Data, maxBytes: Int) async -> Bool
    func boundedPNG(from data: Data, maxPixel: Int) async -> Data?
    func pictureSignals(from data: Data) async -> PictureSignals?
    func screeningFrames(from data: Data, maxPixel: Int, maxFrames: Int) async -> [Data]?
    func ingestProbe(from data: Data, readingSignals: Bool) async -> MediaIngestProbe?
    func dragExportPicture(from data: Data, storedUTI: String, stripMetadata: Bool) async -> (data: Data, uti: String)?
}

public extension MediaDecodeBackend {
    var decodesInProcess: Bool {
        false
    }

    func dragExportPicture(
        from data: Data, storedUTI: String, stripMetadata: Bool
    ) async
    -> (data: Data, uti: String)? {
        stripMetadata ? nil : (data, storedUTI)
    }

    /// Re-encodes an animated picture into a GIF that fits within `maxBytes`, stepping down pixel size and frame count
    /// before giving up so large GIFs and animated WebPs keep animating instead of collapsing to a still frame.
    func boundedAnimatedGIF(
        from data: Data,
        maxBytes: Int,
        tiers: [(maxPixel: Int, maxFrames: Int)] = [(600, 60), (420, 45), (300, 30)]
    ) async
    -> Data? {
        guard maxBytes > 0, !tiers.isEmpty else { return nil }
        for tier in tiers {
            guard !Task.isCancelled else { return nil }
            guard let encoded = await animatedGIF(from: data, maxPixel: tier.maxPixel, maxFrames: tier.maxFrames) else {
                return nil
            }
            if encoded.count <= maxBytes {
                return encoded
            }
        }
        return nil
    }
}

public struct InProcessMediaDecodeBackend: MediaDecodeBackend {
    public let decodesInProcess = true

    public init() {}

    public func thumbnailPNG(from data: Data, maxPixel: Int) async -> Data? {
        ImageDownsampler.thumbnailPNG(from: data, maxPixel: maxPixel)
    }

    public func thumbnailJPEG(from data: Data, maxPixel: Int, maxBytes: Int) async -> Data? {
        ImageDownsampler.thumbnailJPEG(from: data, maxPixel: maxPixel, maxBytes: maxBytes)
    }

    public func snapshotThumbnail(
        from data: Data, maxPixel: Int, maxBytes: Int, keepsTransparency: Bool
    ) async
    -> Data? {
        ImageDownsampler.snapshotThumbnail(
            from: data, maxPixel: maxPixel, maxBytes: maxBytes, keepsTransparency: keepsTransparency
        )
    }

    public func animatedGIF(from data: Data, maxPixel: Int, maxFrames: Int) async -> Data? {
        ImageDownsampler.animatedGIF(from: data, maxPixel: maxPixel, maxFrames: maxFrames)
    }

    public func boundedAnimatedGIF(
        from data: Data, maxBytes: Int, tiers: [(maxPixel: Int, maxFrames: Int)]
    ) async
    -> Data? {
        ImageDownsampler.boundedAnimatedGIF(from: data, maxBytes: maxBytes, tiers: tiers)
    }

    public func svgThumbnailPNG(from data: Data, maxPixel: Int) async -> Data? {
        await SVGThumbnail.png(from: data, maxPixel: maxPixel)
    }

    public func pixelDimensions(of data: Data) async -> (width: Int, height: Int)? {
        ImageDownsampler.pixelDimensions(of: data)
    }

    public func opensAsPDF(_ data: Data, maxBytes: Int) async -> Bool {
        ImageDownsampler.opensAsPDF(data, maxBytes: maxBytes)
    }

    public func boundedPNG(from data: Data, maxPixel: Int) async -> Data? {
        ImageDownsampler.boundedPNG(from: data, maxPixel: maxPixel)
    }

    public func pictureSignals(from data: Data) async -> PictureSignals? {
        PictureSignalReader.read(imageData: data)
    }

    public func screeningFrames(from data: Data, maxPixel: Int, maxFrames: Int) async -> [Data]? {
        ImageDownsampler.screeningFrames(from: data, maxPixel: maxPixel, maxFrames: maxFrames)
    }

    public func ingestProbe(from _: Data, readingSignals _: Bool) async -> MediaIngestProbe? {
        nil
    }

    public func dragExportPicture(
        from data: Data, storedUTI: String, stripMetadata: Bool
    ) async
    -> (data: Data, uti: String)? {
        ImageDownsampler.dragExportPicture(from: data, storedUTI: storedUTI, stripMetadata: stripMetadata)
    }
}

public enum MediaDecoding {
    private static let backend = Mutex<any MediaDecodeBackend>(InProcessMediaDecodeBackend())
    @TaskLocal static var taskOverride: (any MediaDecodeBackend)?

    public static var current: any MediaDecodeBackend {
        taskOverride ?? backend.withLock { $0 }
    }

    public static func install(_ replacement: any MediaDecodeBackend) {
        backend.withLock { $0 = replacement }
    }
}
