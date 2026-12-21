// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// Produces card thumbnails off the main thread. The blob's file read, the decryption and the decode all happen here;
/// the card only receives a small PNG.
@ModelActor
public actor ThumbnailService {
    public struct Thumbnail: Sendable {
        public let data: Data
        public let isAnimated: Bool
    }

    public func isRunningOnMainThread() -> Bool {
        Thread.isMainThread
    }

    static let maxAnimatedFrames = 90
    /// `NSCache` is documented thread-safe by Foundation; configured once at initialization.
    private nonisolated(unsafe) static let animatedPreviews: NSCache<NSUUID, NSData> = {
        let cache = NSCache<NSUUID, NSData>()
        cache.totalCostLimit = 24 * 1024 * 1024
        return cache
    }()

    /// `NSCache` is documented thread-safe by Foundation; configured once at initialization.
    private nonisolated(unsafe) static let stillPreviews: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.countLimit = 12
        cache.totalCostLimit = 4 * 1024 * 1024
        return cache
    }()

    public nonisolated static func prewarm(id: UUID, imageData: Data, maxPixel: Int) async {
        let key = "\(id.uuidString):\(maxPixel)" as NSString
        guard stillPreviews.object(forKey: key) == nil, !imageData.isGIF,
              let png = await MediaDecoding.current.thumbnailPNG(from: imageData, maxPixel: maxPixel) else { return }
        stillPreviews.setObject(png as NSData, forKey: key, cost: png.count)
    }

    public nonisolated static func invalidate(id: UUID) {
        animatedPreviews.removeObject(forKey: id as NSUUID)
        for maxPixel in [480, 600, 768, 1024, 2048] {
            let cacheKey: NSString = "\(id.uuidString):\(maxPixel)" as NSString
            stillPreviews.removeObject(forKey: cacheKey)
        }
        Task { @MainActor in
            ThumbnailCache.shared.remove(for: id)
        }
    }

    public nonisolated static func clearAll() {
        animatedPreviews.removeAllObjects()
        stillPreviews.removeAllObjects()
        if Thread.isMainThread {
            MainActor.assumeIsolated { ThumbnailCache.shared.clear() }
        } else {
            Task { @MainActor in
                ThumbnailCache.shared.clear()
            }
        }
    }

    public func thumbnail(for itemID: UUID, maxPixel: Int) async -> Thumbnail? {
        let stillKey = "\(itemID.uuidString):\(maxPixel)" as NSString
        if let cached = Self.animatedPreviews.object(forKey: itemID as NSUUID) {
            return Thumbnail(data: cached as Data, isAnimated: true)
        }
        if let cached = Self.stillPreviews.object(forKey: stillKey) {
            return Thumbnail(data: cached as Data, isAnimated: false)
        }
        // Use an ephemeral ModelContext so @Attribute(.externalStorage) blobs faulted for thumbnailing are released
        // immediately instead of accumulating in the actor's long-lived context across hundreds of pictures.
        let context = ModelContext(modelContainer)
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID })
        descriptor.fetchLimit = 1
        guard let blob = (try? context.fetch(descriptor))?.first?.blob else { return nil }

        let isMimeAnimated = blob.mimeType == "com.compuserve.gif" || blob.mimeType == "public.gif"
        guard let imageData = blob.decryptedData() else { return nil }
        let isAnimated = isMimeAnimated || imageData.isGIF
        if isAnimated {
            Self.stillPreviews.removeObject(forKey: stillKey)
            if let cached = Self.animatedPreviews.object(forKey: itemID as NSUUID) {
                return Thumbnail(data: cached as Data, isAnimated: true)
            }
            if let gif = await MediaDecoding.current.animatedGIF(
                from: imageData,
                maxPixel: maxPixel,
                maxFrames: Self.maxAnimatedFrames
            ) {
                Self.animatedPreviews.setObject(gif as NSData, forKey: itemID as NSUUID, cost: gif.count)
                return Thumbnail(data: gif, isAnimated: true)
            }
        }
        if let png = await MediaDecoding.current.thumbnailPNG(from: imageData, maxPixel: maxPixel) {
            Self.stillPreviews.setObject(png as NSData, forKey: stillKey, cost: png.count)
            return Thumbnail(data: png, isAnimated: false)
        }
        guard let svg = await MediaDecoding.current.svgThumbnailPNG(from: imageData, maxPixel: maxPixel) else {
            return nil
        }
        return Thumbnail(data: svg, isAnimated: false)
    }
}
