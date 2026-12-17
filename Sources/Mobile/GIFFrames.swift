// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import PestoCore
import UIKit

/// Streams a GIF's frames one at a time via `CGImageSource` + `CADisplayLink` from the small GIF the thumbnail
/// service already made (`ImageDownsampler.animatedGIF`), preserving every frame's exact delay without
/// double-decimating
/// or holding all decoded bitmaps in memory at once.
enum GIFFrames {
    struct Animation {
        let id = UUID()
        let data: Data
        let maxPixel: Int
        let durations: [TimeInterval]
        let firstFrame: UIImage

        init(data: Data, maxPixel: Int, durations: [TimeInterval], firstFrame: UIImage) {
            self.data = data
            self.maxPixel = maxPixel
            self.durations = durations
            self.firstFrame = firstFrame
        }

        init(frames: [UIImage], duration: TimeInterval) {
            data = Data()
            maxPixel = Budget.card.maxPixel
            let perFrame = frames.isEmpty ? 0.1 : max(0.02, duration / Double(frames.count))
            durations = Array(repeating: perFrame, count: frames.count)
            firstFrame = frames.first ?? UIImage()
        }

        var duration: TimeInterval {
            durations.reduce(0, +)
        }

        var frameCount: Int {
            durations.count
        }

        var byteCost: Int {
            data.count + (firstFrame.cgImage.map { $0.bytesPerRow * $0.height } ?? 0)
        }

        func decodeFrame(at index: Int, from source: CGImageSource) -> UIImage? {
            let options = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel
            ] as CFDictionary
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, index, options) else { return nil }
            return UIImage(cgImage: cgImage)
        }
    }

    struct Budget: Equatable {
        let maxPixel: Int
        let maxBytes: Int

        static let card = Budget(maxPixel: 360, maxBytes: 12 * 1024 * 1024)
        static let detail = Budget(maxPixel: 720, maxBytes: 48 * 1024 * 1024)
    }

    /// How many of `total` frames of `frameBytes` each fit the budget, and the step between the frames kept.
    static func plan(total: Int, frameBytes: Int, maxBytes: Int) -> (count: Int, step: Int) {
        guard total > 0, frameBytes > 0 else { return (0, 1) }
        let fitting = max(1, min(total, maxBytes / frameBytes))
        let step = max(1, Int((Double(total) / Double(fitting)).rounded(.up)))
        return (Int((Double(total) / Double(step)).rounded(.up)), step)
    }

    @concurrent
    static func decode(_ data: Data, budget: Budget) async -> Animation? {
        guard let source = CGImageSourceCreateWithData(
            data as CFData,
            [kCGImageSourceShouldCache: false] as CFDictionary
        ) else { return nil }
        let total = CGImageSourceGetCount(source)
        guard total > 1, total <= 2000 else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: budget.maxPixel
        ] as CFDictionary
        guard let first = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        let rawFirst = UIImage(cgImage: first)
        let firstFrame = rawFirst.preparingForDisplay() ?? rawFirst
        let durations = (0..<total).map { delay(source, at: $0) }
        return Animation(data: data, maxPixel: budget.maxPixel, durations: durations, firstFrame: firstFrame)
    }

    private static func delay(_ source: CGImageSource, at index: Int) -> TimeInterval {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let raw = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
        return AnimatedImagePlayback.normalizedDuration(raw)
    }
}

/// Whether a picture plays: an animated one, on screen, not covered, and not under Reduce Motion (first frame then).
enum CardAnimation {
    static func plays(
        isAnimated: Bool, isOnScreen: Bool, isMenuPreview: Bool = false, isConcealed: Bool, reduceMotion: Bool
    )
    -> Bool {
        isAnimated && (isOnScreen || isMenuPreview) && !isConcealed && !reduceMotion
    }
}
