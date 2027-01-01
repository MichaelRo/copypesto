// SPDX-License-Identifier: MIT
import Foundation
import os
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

    /// Isolated cache + invalidation generation scope. Production uses `.shared`; parallel tests bind `$taskScope`
    /// so unrelated `ThumbnailService.clearAll()` calls cannot race a long GIF decode.
    final class CacheScope: Sendable {
        static let shared = CacheScope()

        let generations = Mutex(InvalidationGenerations())

        /// `NSCache` is documented thread-safe by Foundation; configured once at initialization.
        nonisolated(unsafe) let animatedPreviews: NSCache<NSUUID, NSData> = {
            let cache = NSCache<NSUUID, NSData>()
            #if os(macOS)
            cache.totalCostLimit = 16 * 1024 * 1024
            #else
            cache.totalCostLimit = 12 * 1024 * 1024
            #endif
            return cache
        }()

        /// `NSCache` is documented thread-safe by Foundation; configured once at initialization.
        nonisolated(unsafe) let stillPreviews: NSCache<NSString, NSData> = {
            let cache = NSCache<NSString, NSData>()
            cache.countLimit = 12
            cache.totalCostLimit = 4 * 1024 * 1024
            return cache
        }()
    }

    @TaskLocal static var taskScope: CacheScope?

    private nonisolated static var scope: CacheScope {
        taskScope ?? .shared
    }

    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "ThumbnailService")

    private nonisolated static func logFailure(_ reason: String) {
        guard !Task.isCancelled else { return }
        logger.error("No card picture: \(reason, privacy: .public)")
    }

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

    static func cachedHoverStill(for id: UUID) -> Data? {
        let key = "\(id.uuidString):\(hoverMediaMaxPixel)" as NSString
        return scope.stillPreviews.object(forKey: key) as Data?
    }

    static func sanitizedHoverMedia(
        id: UUID, from raw: Data, isSVG: Bool, isMimeAnimated: Bool
    ) async
    -> (Data?, Bool) {
        let token = currentToken(for: id)
        if isSVG {
            let key = "\(id.uuidString):\(hoverMediaMaxPixel)" as NSString
            if let cached = scope.stillPreviews.object(forKey: key) as Data? {
                return (cached, false)
            }
            let png = await MediaDecoding.current.svgThumbnailPNG(from: raw, maxPixel: hoverMediaMaxPixel)
            guard let png, storeStillIfCurrent(png, forKey: key, token: token, id: id) else { return (nil, false) }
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
        let key = "\(id.uuidString):\(hoverMediaMaxPixel)" as NSString
        if let cached = scope.stillPreviews.object(forKey: key) as Data? {
            return (cached, false)
        }
        let png = await MediaDecoding.current.thumbnailPNG(from: raw, maxPixel: hoverMediaMaxPixel)
        guard let png, storeStillIfCurrent(png, forKey: key, token: token, id: id) else { return (nil, false) }
        return (png, false)
    }

    private nonisolated static func currentToken(for id: UUID) -> InvalidationGenerations.Token {
        scope.generations.withLock { $0.token(for: id) }
    }

    private nonisolated static func shouldRetryAfterGlobalClear(
        of id: UUID, since prior: InvalidationGenerations.Token
    )
    -> Bool {
        scope.generations.withLock { $0.shouldRetryAfterGlobalClear(of: id, since: prior) }
    }

    private nonisolated static func isCurrent(_ token: InvalidationGenerations.Token, for id: UUID) -> Bool {
        !Task.isCancelled && scope.generations.withLock { $0.token(for: id) == token }
    }

    private nonisolated static func storeStillIfCurrent(
        _ data: Data, forKey key: NSString, token: InvalidationGenerations.Token, id: UUID
    )
    -> Bool {
        guard !Task.isCancelled else { return false }
        let active = scope
        return active.generations.withLock { state in
            guard state.token(for: id) == token else { return false }
            active.stillPreviews.setObject(data as NSData, forKey: key, cost: data.count)
            return true
        }
    }

    private nonisolated static func storeAnimatedIfCurrent(
        _ data: Data, token: InvalidationGenerations.Token, id: UUID
    )
    -> Bool {
        guard !Task.isCancelled else { return false }
        let active = scope
        return active.generations.withLock { state in
            guard state.token(for: id) == token else { return false }
            active.animatedPreviews.setObject(data as NSData, forKey: id as NSUUID, cost: data.count)
            return true
        }
    }

    public nonisolated static func prewarm(id: UUID, imageData: Data, maxPixel: Int) async {
        let key = "\(id.uuidString):\(maxPixel)" as NSString
        guard scope.stillPreviews.object(forKey: key) == nil, !imageData.isGIF else { return }
        let token = currentToken(for: id)
        guard let png = await MediaDecoding.current.thumbnailPNG(from: imageData, maxPixel: maxPixel) else { return }
        _ = storeStillIfCurrent(png, forKey: key, token: token, id: id)
    }

    public nonisolated static func invalidate(id: UUID) {
        let active = scope
        active.generations.withLock { state in
            state.invalidate(id: id)
            active.animatedPreviews.removeObject(forKey: id as NSUUID)
            for maxPixel in [320, 400, 480, 600, 768, 1024, 2048] {
                let cacheKey: NSString = "\(id.uuidString):\(maxPixel)" as NSString
                active.stillPreviews.removeObject(forKey: cacheKey)
            }
        }
        if active === CacheScope.shared {
            Task { @MainActor in
                ThumbnailCache.shared.remove(for: id)
            }
        }
    }

    /// Releases cached encoded previews during idle shelf hide or memory pressure without advancing invalidation
    /// generations (P0-6).
    public nonisolated static func trimEncodedPreviews() {
        let active = scope
        active.generations.withLock { _ in
            active.animatedPreviews.removeAllObjects()
            active.stillPreviews.removeAllObjects()
        }
    }

    /// Clears cached thumbnails. Pass `allowRetry: true` only for non-pinned history clears where surviving pinned
    /// clips may safely retry once; History Lock and full wipes keep `allowRetry: false` so in-flight decodes never
    /// repopulate decrypted thumbnails after a lock or wipe.
    public nonisolated static func clearAll(allowRetry: Bool = false) {
        let active = scope
        active.generations.withLock { state in
            state.invalidateAll(retryable: allowRetry)
            active.animatedPreviews.removeAllObjects()
            active.stillPreviews.removeAllObjects()
        }
        guard active === CacheScope.shared else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated { ThumbnailCache.shared.clear() }
        } else {
            Task { @MainActor in
                ThumbnailCache.shared.clear()
            }
        }
    }

    public func thumbnail(for itemID: UUID, maxPixel: Int) async -> Thumbnail? {
        for attempt in 0..<2 {
            let token = Self.currentToken(for: itemID)
            if let result = await loadThumbnail(for: itemID, maxPixel: maxPixel, token: token) {
                return result
            }
            // Retry once only if a retryable clear (Clear History keeping pinned clips) raced the decode. History Lock,
            // Clear Everything, and per-item invalidations never retry.
            guard attempt == 0, !Task.isCancelled, Self.shouldRetryAfterGlobalClear(of: itemID, since: token) else {
                return nil
            }
        }
        return nil
    }

    private struct SealedBlobDTO {
        let ciphertext: Data
        let nonce: Data
        let aad: Data?
        let mimeType: String
    }

    private func loadThumbnail(
        for itemID: UUID, maxPixel: Int, token: InvalidationGenerations.Token
    ) async
    -> Thumbnail? {
        let active = Self.scope
        let stillKey = "\(itemID.uuidString):\(maxPixel)" as NSString
        guard !Task.isCancelled else { return nil }
        if let cached = active.animatedPreviews.object(forKey: itemID as NSUUID) {
            return Thumbnail(data: cached as Data, isAnimated: true)
        }
        if let cached = active.stillPreviews.object(forKey: stillKey) {
            return Thumbnail(data: cached as Data, isAnimated: false)
        }
        guard !Task.isCancelled else { return nil }
        guard let dto = fetchSealedBlobDTO(for: itemID) else {
            Self.logFailure("the clip's stored picture was not found")
            return nil
        }
        guard !Task.isCancelled else { return nil }
        let envelope = BlobEncryption.EncryptedEnvelope(ciphertext: dto.ciphertext, nonce: dto.nonce)
        let imageData: Data
        do {
            imageData = try BlobEncryption().decrypt(envelope, associatedData: dto.aad)
        } catch {
            Self.logFailure("the stored picture did not open (\(error.localizedDescription))")
            return nil
        }
        guard !Task.isCancelled else { return nil }
        let isAnimated = dto.mimeType == "com.compuserve.gif" || dto.mimeType == "public.gif" || imageData.isGIF
        return await decodeThumbnail(
            from: imageData, isAnimated: isAnimated, maxPixel: maxPixel, stillKey: stillKey,
            token: token, itemID: itemID, active: active
        )
    }

    private func fetchSealedBlobDTO(for itemID: UUID) -> SealedBlobDTO? {
        // Phase A (serialized with destructive deletes via StoreMutationGate): open an ephemeral ModelContext,
        // prefetch `\.blob`, and eagerly copy `_PFExternalReferenceData` into contiguous Data inside autoreleasepool
        // so releasing the gate (and any concurrent delete) cannot SIGTRAP during Phase-B decryption/decode.
        StoreMutationGate.withReadLock(for: modelContainer) {
            autoreleasepool { () -> SealedBlobDTO? in
                guard !Task.isCancelled else { return nil }
                let context = ModelContext(modelContainer)
                var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID })
                descriptor.fetchLimit = 1
                descriptor.relationshipKeyPathsForPrefetching = [\.blob]
                guard let blob = (try? context.fetch(descriptor))?.first?.blob else { return nil }
                return SealedBlobDTO(
                    ciphertext: StoreMutationGate.copyDetached(blob.encryptedData),
                    nonce: StoreMutationGate.copyDetached(blob.nonceData),
                    aad: blob.associatedData,
                    mimeType: blob.mimeType
                )
            }
        }
    }

    // swiftlint:disable:next function_parameter_count
    private func decodeThumbnail(
        from imageData: Data, isAnimated: Bool, maxPixel: Int, stillKey: NSString,
        token: InvalidationGenerations.Token, itemID: UUID, active: CacheScope
    ) async
    -> Thumbnail? {
        if isAnimated {
            active.stillPreviews.removeObject(forKey: stillKey)
            if let cached = active.animatedPreviews.object(forKey: itemID as NSUUID) {
                return Thumbnail(data: cached as Data, isAnimated: true)
            }
            guard !Task.isCancelled else { return nil }
            let tiers = [(maxPixel, Self.maxAnimatedFrames), (min(maxPixel, 360), 60), (min(maxPixel, 280), 40)]
            if let gif = await MediaDecoding.current.boundedAnimatedGIF(
                from: imageData, maxBytes: Self.maxCardAnimatedBytes, tiers: tiers
            ) {
                guard Self.storeAnimatedIfCurrent(gif, token: token, id: itemID) else {
                    Self.logFailure("the clip changed while its GIF was being made")
                    return nil
                }
                return Thumbnail(data: gif, isAnimated: true)
            }
        }
        guard !Task.isCancelled else { return nil }
        if let png = await MediaDecoding.current.thumbnailPNG(from: imageData, maxPixel: maxPixel) {
            guard Self.storeStillIfCurrent(png, forKey: stillKey, token: token, id: itemID) else {
                Self.logFailure("the clip changed while its picture was being made")
                return nil
            }
            return Thumbnail(data: png, isAnimated: false)
        }
        guard !Task.isCancelled else { return nil }
        guard let svg = await MediaDecoding.current.svgThumbnailPNG(from: imageData, maxPixel: maxPixel) else {
            Self.logFailure("the picture could not be decoded")
            return nil
        }
        guard Self.isCurrent(token, for: itemID) else {
            Self.logFailure("the clip changed while its picture was being made")
            return nil
        }
        return Thumbnail(data: svg, isAnimated: false)
    }
}
