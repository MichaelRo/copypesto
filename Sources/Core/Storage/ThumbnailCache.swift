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

        public init(
            image: PlatformImage,
            isAnimated: Bool,
            byteSize: Int,
            backdrop: PlatformImage? = nil
        ) {
            self.image = image
            self.isAnimated = isAnimated
            self.byteSize = byteSize
            self.backdrop = backdrop
        }
    }

    private final class Box {
        let entry: Entry
        init(_ entry: Entry) {
            self.entry = entry
        }
    }

    private let storage = NSCache<NSUUID, Box>()

    public init(byteLimit: Int = 32 * 1024 * 1024, countLimit: Int = 64) {
        storage.totalCostLimit = byteLimit
        storage.countLimit = countLimit
    }

    public func entry(for id: UUID, byteSize: Int) -> Entry? {
        storage.object(forKey: id as NSUUID)?.entry.matching(byteSize: byteSize)
    }

    public func store(_ entry: Entry, for id: UUID) {
        let rawCost = max(1, Self.byteCost(of: entry.image) + (entry.backdrop.map(Self.byteCost(of:)) ?? 0))
        // Clamp to totalCostLimit so a single large image is not silently rejected on insert by NSCache.
        let cost = storage.totalCostLimit > 0 ? min(rawCost, storage.totalCostLimit) : rawCost
        storage.setObject(Box(entry), forKey: id as NSUUID, cost: cost)
    }

    /// True backing bitmap byte cost: `bytesPerRow * height` accounts for `@2x`/`@3x` pixel scale and wide-gamut
    /// (`RGBAh` / Display-P3) pixel formats instead of undercounting points by 4–9×, without forcing synchronous
    /// rasterization of closure-backed `NSImage`s.
    public static func byteCost(of image: PlatformImage) -> Int {
        #if os(macOS)
        if let bitmap = image.representations.lazy.compactMap({ $0 as? NSBitmapImageRep }).first,
           bitmap.pixelsHigh > 0, bitmap.bytesPerRow > 0
        {
            return max(1, bitmap.bytesPerRow * bitmap.pixelsHigh)
        }
        if let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0,
           let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        {
            return max(1, cgImage.bytesPerRow * cgImage.height)
        }
        return max(1, Int(image.size.width * image.size.height * 4))
        #else
        if let cgImage = image.cgImage {
            return max(1, cgImage.bytesPerRow * cgImage.height)
        }
        let scale = max(1, image.scale)
        return max(1, Int(image.size.width * scale * image.size.height * scale * 4))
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
