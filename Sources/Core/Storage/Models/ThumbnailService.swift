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

    private struct GenerationState {
        var global: UInt64 = 0
        var perItem: [UUID: UInt64] = [:]

        mutating func invalidate(id: UUID) {
            if perItem.count >= 256, perItem[id] == nil {
                global &+= 1
                perItem.removeAll(keepingCapacity: true)
            } else {
                perItem[id, default: 0] &+= 1
            }
        }

        mutating func clearAll() {
            global &+= 1
            perItem.removeAll(keepingCapacity: true)
        }

        func token(for id: UUID) -> (global: UInt64, item: UInt64) {
            (global, perItem[id, default: 0])
        }
    }

    private static let generations = Mutex(GenerationState())

    public func isRunningOnMainThread() -> Bool {
        Thread.isMainThread
    }

    static let maxAnimatedFrames = 90
    static let hoverMediaMaxPixel = 1024

    static func sanitizedHoverMedia(
        from raw: Data, isSVG: Bool, isMimeAnimated: Bool
    ) async
    -> (Data?, Bool) {
        if isSVG {
            let png = await MediaDecoding.current.svgThumbnailPNG(from: raw, maxPixel: hoverMediaMaxPixel)
            return (png, false)
        }
        if isMimeAnimated || raw.isGIF {
            if let gif = await MediaDecoding.current.animatedGIF(
                from: raw, maxPixel: hoverMediaMaxPixel, maxFrames: maxAnimatedFrames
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

    private nonisolated static func currentToken(for id: UUID) -> (global: UInt64, item: UInt64) {
        generations.withLock { $0.token(for: id) }
    }

    private nonisolated static func isCurrent(_ token: (global: UInt64, item: UInt64), for id: UUID) -> Bool {
        !Task.isCancelled && generations.withLock { $0.token(for: id) == token }
    }

    public nonisolated static func prewarm(id: UUID, imageData: Data, maxPixel: Int) async {
        let key = "\(id.uuidString):\(maxPixel)" as NSString
        guard stillPreviews.object(forKey: key) == nil, !imageData.isGIF else { return }
        let token = currentToken(for: id)
        guard let png = await MediaDecoding.current.thumbnailPNG(from: imageData, maxPixel: maxPixel),
              isCurrent(token, for: id) else { return }
        stillPreviews.setObject(png as NSData, forKey: key, cost: png.count)
    }

    public nonisolated static func invalidate(id: UUID) {
        generations.withLock { $0.invalidate(id: id) }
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
        generations.withLock { $0.clearAll() }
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
            if let gif = await MediaDecoding.current.animatedGIF(
                from: imageData,
                maxPixel: maxPixel,
                maxFrames: Self.maxAnimatedFrames
            ) {
                if Self.isCurrent(token, for: itemID) {
                    Self.animatedPreviews.setObject(gif as NSData, forKey: itemID as NSUUID, cost: gif.count)
                }
                return Thumbnail(data: gif, isAnimated: true)
            }
        }
        if let png = await MediaDecoding.current.thumbnailPNG(from: imageData, maxPixel: maxPixel) {
            if Self.isCurrent(token, for: itemID) {
                Self.stillPreviews.setObject(png as NSData, forKey: stillKey, cost: png.count)
            }
            return Thumbnail(data: png, isAnimated: false)
        }
        guard let svg = await MediaDecoding.current.svgThumbnailPNG(from: imageData, maxPixel: maxPixel) else {
            return nil
        }
        return Thumbnail(data: svg, isAnimated: false)
    }
}
