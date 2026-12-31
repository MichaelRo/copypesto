// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
#endif
import Foundation

/// Card pictures already made, kept in memory. A card that scrolls out of the row and back in is built again, and
/// without this each return decrypted the whole picture, shrank it and decoded the result again, which is what made a
/// shelf of screenshots heavy to scroll. Cleared when the history locks or is cleared, like the decrypted previews.
@MainActor
public final class ThumbnailCache {
    public static let shared = ThumbnailCache()

    public struct Entry {
        public let image: PlatformImage
        public let isAnimated: Bool
        /// The clip's size when the picture was made. A still that becomes its GIF changes the size, so the cached
        /// still
        /// is not offered for it.
        public let byteSize: Int
        /// Optional pre-rendered low-res backdrop for `.fit` cards (memory-only; never populated for secrets, NSFW,
        /// pending, or covered clips). Automatically purged on History Lock / Clear History alongside `image`.
        public let backdrop: PlatformImage?
        /// Actual encoded byte count of the bounded preview (when known), preventing a 30 MB source GIF downsampled
        /// to 2 MB from charging 12 MB against the cache cap (P0-6).
        public let encodedCostBytes: Int?

        public init(
            image: PlatformImage,
            isAnimated: Bool,
            byteSize: Int,
            backdrop: PlatformImage? = nil,
            encodedCostBytes: Int? = nil
        ) {
            self.image = image
            self.isAnimated = isAnimated
            self.byteSize = byteSize
            self.backdrop = backdrop
            self.encodedCostBytes = encodedCostBytes
        }
    }

    private final class Box {
        let entry: Entry
        init(_ entry: Entry) {
            self.entry = entry
        }
    }

    private let storage = NSCache<NSUUID, Box>()

    public init(byteLimit: Int = 16 * 1024 * 1024, countLimit: Int = 64) {
        storage.totalCostLimit = byteLimit
        storage.countLimit = countLimit
    }

    public func entry(for id: UUID, byteSize: Int) -> Entry? {
        storage.object(forKey: id as NSUUID)?.entry.matching(byteSize: byteSize)
    }

    public func store(_ entry: Entry, for id: UUID) {
        let imageCost = Self.byteCost(
            of: entry.image,
            isAnimated: entry.isAnimated,
            encodedBytes: entry.encodedCostBytes ?? entry.byteSize
        )
        let backdropCost = entry.backdrop.map { Self.byteCost(of: $0) } ?? 0
        let (sum, overflow) = imageCost.addingReportingOverflow(backdropCost)
        let rawCost = max(1, overflow ? Int.max : sum)
        // Clamp to totalCostLimit so a single large image is not silently rejected on insert by NSCache.
        let cost = storage.totalCostLimit > 0 ? min(rawCost, storage.totalCostLimit) : rawCost
        storage.setObject(Box(entry), forKey: id as NSUUID, cost: cost)
    }

    /// True backing bitmap byte cost: `bytesPerRow * height` accounts for `@2x`/`@3x` pixel scale and wide-gamut
    /// (`RGBAh` / Display-P3) pixel formats instead of undercounting points by 4–9×, without forcing synchronous
    /// rasterization of closure-backed `NSImage`s. Multi-frame animated GIFs also account for retained frames/source
    /// bytes so a 12 MB GIF cannot sneak past the cache budget as a single frame (P0-6).
    public static func byteCost(
        of image: PlatformImage,
        isAnimated: Bool = false,
        encodedBytes: Int = 0
    )
    -> Int {
        let clampedEncoded = max(0, encodedBytes)
        #if os(macOS)
        if let bitmap = image.representations.lazy.compactMap({ $0 as? NSBitmapImageRep }).first,
           bitmap.pixelsHigh > 0, bitmap.bytesPerRow > 0
        {
            let (rawSingle, singleOverflow) = bitmap.bytesPerRow.multipliedReportingOverflow(by: bitmap.pixelsHigh)
            let singleFrame = max(1, singleOverflow ? Int.max : rawSingle)
            let frameCount = max(1, (bitmap.value(forProperty: .frameCount) as? Int) ?? 1)
            if isAnimated || frameCount > 1 {
                let cappedMultiplier = min(max(frameCount, 2), 6)
                let (product, overflow) = singleFrame.multipliedReportingOverflow(by: cappedMultiplier)
                let multiFrame = overflow ? Int.max : product
                return max(singleFrame, max(multiFrame, min(clampedEncoded, 12 * 1024 * 1024)))
            }
            return singleFrame
        }
        if let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0,
           let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        {
            let (rawSingle, singleOverflow) = cgImage.bytesPerRow.multipliedReportingOverflow(by: cgImage.height)
            let singleFrame = max(1, singleOverflow ? Int.max : rawSingle)
            return isAnimated ? max(singleFrame, min(clampedEncoded, 12 * 1024 * 1024)) : singleFrame
        }
        let fallback = max(1, Int(image.size.width * image.size.height * 4))
        return isAnimated ? max(fallback, min(clampedEncoded, 12 * 1024 * 1024)) : fallback
        #else
        if let cgImage = image.cgImage {
            let (rawSingle, singleOverflow) = cgImage.bytesPerRow.multipliedReportingOverflow(by: cgImage.height)
            let singleFrame = max(1, singleOverflow ? Int.max : rawSingle)
            return isAnimated ? max(singleFrame, min(clampedEncoded, 6 * 1024 * 1024)) : singleFrame
        }
        let scale = max(1, image.scale)
        let fallback = max(1, Int(image.size.width * scale * image.size.height * scale * 4))
        return isAnimated ? max(fallback, min(clampedEncoded, 6 * 1024 * 1024)) : fallback
        #endif
    }

    public func remove(for id: UUID) {
        storage.removeObject(forKey: id as NSUUID)
    }

    public func clear() {
        storage.removeAllObjects()
    }
}

private extension ThumbnailCache.Entry {
    func matching(byteSize: Int) -> ThumbnailCache.Entry? {
        self.byteSize == byteSize ? self : nil
    }
}
