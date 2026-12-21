// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Synchronization

/// Produces card thumbnails off the main thread. The blob's file read, the decryption and the decode all happen here;
/// the card only receives a small PNG.
@ModelActor
public actor ThumbnailService {
    public struct Thumbnail: Sendable {
        public let data: Data
        public let isAnimated: Bool
    }

    private static let generations = Mutex(InvalidationGenerations())

    public func isRunningOnMainThread() -> Bool {
        Thread.isMainThread
    }

    static let maxAnimatedFrames = 90
    static let hoverMediaMaxPixel = 1024
    #if os(macOS)
    private static let maxCardAnimatedBytes = 12 * 1024 * 1024
    private static let maxHoverAnimatedBytes = 16 * 1024 * 1024
    #else
    private static let maxCardAnimatedBytes = 6 * 1024 * 1024
    private static let maxHoverAnimatedBytes = 8 * 1024 * 1024
    #endif

    static func sanitizedHoverMedia(
        from raw: Data, isSVG: Bool, isMimeAnimated: Bool
    ) async
    -> (Data?, Bool) {
        if isSVG {
            let png = await MediaDecoding.current.svgThumbnailPNG(from: raw, maxPixel: hoverMediaMaxPixel)
            return (png, false)
        }
        if isMimeAnimated || raw.isGIF {
            if let gif = await MediaDecoding.current.boundedAnimatedGIF(
                from: raw,
                maxBytes: maxHoverAnimatedBytes,
                tiers: [(hoverMediaMaxPixel, maxAnimatedFrames), (720, 60), (480, 45)]
            ) {
                return (gif, true)
            }
        }
        let png = await MediaDecoding.current.thumbnailPNG(from: raw, maxPixel: hoverMediaMaxPixel)
        return (png, false)
    }

    /// `NSCache` is documented thread-safe by Foundation; configured once at initialization.
    private nonisolated(unsafe) static let animatedPreviews: NSCache<NSUUID, NSData> = {
        let cache = NSCache<NSUUID, NSData>()
        #if os(macOS)
        cache.totalCostLimit = 48 * 1024 * 1024
        #else
        cache.totalCostLimit = 24 * 1024 * 1024
        #endif
        return cache
    }()

    /// `NSCache` is documented thread-safe by Foundation; configured once at initialization.
    private nonisolated(unsafe) static let stillPreviews: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.countLimit = 12
        cache.totalCostLimit = 4 * 1024 * 1024
        return cache
    }()

    private nonisolated static func currentToken(for id: UUID) -> InvalidationGenerations.Token {
        generations.withLock { $0.token(for: id) }
    }

    private nonisolated static func isCurrent(_ token: InvalidationGenerations.Token, for id: UUID) -> Bool {
        !Task.isCancelled && generations.withLock { $0.token(for: id) == token }
    }

    private nonisolated static func storeStillIfCurrent(
        _ data: Data, forKey key: NSString, token: InvalidationGenerations.Token, id: UUID
    )
    -> Bool {
        guard !Task.isCancelled else { return false }
        return generations.withLock { state in
            guard state.token(for: id) == token else { return false }
            stillPreviews.setObject(data as NSData, forKey: key, cost: data.count)
            return true
        }
    }

    private nonisolated static func storeAnimatedIfCurrent(
        _ data: Data, token: InvalidationGenerations.Token, id: UUID
    )
    -> Bool {
        guard !Task.isCancelled else { return false }
        return generations.withLock { state in
            guard state.token(for: id) == token else { return false }
            animatedPreviews.setObject(data as NSData, forKey: id as NSUUID, cost: data.count)
            return true
        }
    }

    public nonisolated static func prewarm(id: UUID, imageData: Data, maxPixel: Int) async {
        let key = "\(id.uuidString):\(maxPixel)" as NSString
        guard stillPreviews.object(forKey: key) == nil, !imageData.isGIF else { return }
        let token = currentToken(for: id)
        guard let png = await MediaDecoding.current.thumbnailPNG(from: imageData, maxPixel: maxPixel) else { return }
        _ = storeStillIfCurrent(png, forKey: key, token: token, id: id)
    }

    public nonisolated static func invalidate(id: UUID) {
        generations.withLock { state in
            state.invalidate(id: id)
            animatedPreviews.removeObject(forKey: id as NSUUID)
            for maxPixel in [480, 600, 768, 1024, 2048] {
                let cacheKey: NSString = "\(id.uuidString):\(maxPixel)" as NSString
                stillPreviews.removeObject(forKey: cacheKey)
            }
        }
        Task { @MainActor in
            ThumbnailCache.shared.remove(for: id)
        }
    }

    public nonisolated static func clearAll() {
        generations.withLock { state in
            state.invalidateAll()
            animatedPreviews.removeAllObjects()
            stillPreviews.removeAllObjects()
        }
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
        let token = Self.currentToken(for: itemID)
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
            if let gif = await MediaDecoding.current.boundedAnimatedGIF(
                from: imageData,
                maxBytes: Self.maxCardAnimatedBytes,
                tiers: [
                    (maxPixel, Self.maxAnimatedFrames),
                    (min(maxPixel, 360), 60),
                    (min(maxPixel, 280), 40)
                ]
            ) {
                guard Self.storeAnimatedIfCurrent(gif, token: token, id: itemID) else { return nil }
                return Thumbnail(data: gif, isAnimated: true)
            }
        }
        if let png = await MediaDecoding.current.thumbnailPNG(from: imageData, maxPixel: maxPixel) {
            guard Self.storeStillIfCurrent(png, forKey: stillKey, token: token, id: itemID) else { return nil }
            return Thumbnail(data: png, isAnimated: false)
        }
        guard let svg = await MediaDecoding.current.svgThumbnailPNG(from: imageData, maxPixel: maxPixel),
              Self.isCurrent(token, for: itemID) else
        {
            return nil
        }
        return Thumbnail(data: svg, isAnimated: false)
    }
}
