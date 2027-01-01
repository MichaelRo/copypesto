// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI
import Synchronization
import UIKit

/// A picture clip's picture (or a link's stored preview picture), made off the main thread by the store's one
/// `ThumbnailService` and decoded off it too. Card-sized pictures are kept in `ThumbnailCache`, so scrolling back to a
/// card does not open the picture again; the detail view's larger one is not.
enum CardMedia {
    private final class BoxedAnimation {
        let animation: GIFFrames.Animation
        init(_ animation: GIFFrames.Animation) {
            self.animation = animation
        }
    }

    private final class BoxedLinkStill {
        let image: UIImage
        let isAnimated: Bool
        init(image: UIImage, isAnimated: Bool) {
            self.image = image
            self.isAnimated = isAnimated
        }
    }

    static let animationCacheByteLimit = 10 * 1024 * 1024
    static let linkStillCacheByteLimit = 6 * 1024 * 1024

    @MainActor private static let animationCache: NSCache<NSString, BoxedAnimation> = {
        let cache = NSCache<NSString, BoxedAnimation>()
        cache.countLimit = 8
        cache.totalCostLimit = animationCacheByteLimit
        return cache
    }()

    @MainActor private static let linkStillCache: NSCache<NSString, BoxedLinkStill> = {
        let cache = NSCache<NSString, BoxedLinkStill>()
        cache.countLimit = 32
        cache.totalCostLimit = linkStillCacheByteLimit
        return cache
    }()

    @MainActor
    static func clearAnimationCache() {
        animationCache.removeAllObjects()
        linkStillCache.removeAllObjects()
    }

    @MainActor
    static func cachedLinkMedia(for itemID: UUID, contentHash: String) -> (image: UIImage, isAnimated: Bool)? {
        let key = "\(itemID.uuidString):\(contentHash)" as NSString
        guard let hit = linkStillCache.object(forKey: key) else { return nil }
        return (hit.image, hit.isAnimated)
    }

    @MainActor
    static func cacheLinkMedia(_ image: UIImage, isAnimated: Bool, for itemID: UUID, contentHash: String) {
        let key = "\(itemID.uuidString):\(contentHash)" as NSString
        let rawCost = ThumbnailCache.byteCost(of: image, isAnimated: isAnimated)
        let cost = min(max(1, rawCost), linkStillCacheByteLimit)
        linkStillCache.setObject(
            BoxedLinkStill(image: image, isAnimated: isAnimated),
            forKey: key,
            cost: cost
        )
    }

    static let cardPixel = 480

    struct Picture {
        let image: UIImage
        let isAnimated: Bool
        var backdrop: UIImage?
        var animation: GIFFrames.Animation?
    }

    /// A GIF's frames are decoded only when `frames` names a budget, from the service's small GIF (it caches it).
    /// `ThumbnailCache` hits return immediately without blocking on `ScrollDecodeLimiter`; only cache misses are
    /// concurrency-bounded while scrolling (I1).
    @MainActor
    static func picture(
        itemID: UUID,
        byteSize: Int,
        container: ModelContainer?,
        maxPixel: Int,
        frames: GIFFrames.Budget? = nil,
        allowsBackdrop: Bool = true
    ) async
    -> Picture? {
        let caches = maxPixel <= cardPixel
        if caches, let cached = ThumbnailCache.shared.entry(for: itemID, byteSize: byteSize),
           !(cached.isAnimated && frames != nil)
        {
            return Picture(
                image: cached.image,
                isAnimated: cached.isAnimated,
                backdrop: allowsBackdrop ? cached.backdrop : nil
            )
        }
        guard let container else { return nil }
        guard await ScrollDecodeLimiter.shared.acquire() else { return nil }
        defer { ScrollDecodeLimiter.shared.releaseSoon() }
        guard !Task.isCancelled else { return nil }
        let service = await ThumbnailServices.shared.service(for: container)
        guard !Task.isCancelled,
              let thumbnail = await service.thumbnail(for: itemID, maxPixel: maxPixel),
              !Task.isCancelled,
              let decoded = await decode(
                  thumbnail.data,
                  maxPixel: maxPixel,
                  makesBackdrop: caches && allowsBackdrop
              ),
              !Task.isCancelled else { return nil }
        if caches {
            ThumbnailCache.shared.store(
                .init(
                    image: decoded.image,
                    isAnimated: thumbnail.isAnimated,
                    byteSize: byteSize,
                    backdrop: decoded.backdrop,
                    encodedCostBytes: thumbnail.data.count
                ),
                for: itemID
            )
        }
        var picture = Picture(
            image: decoded.image,
            isAnimated: thumbnail.isAnimated,
            backdrop: decoded.backdrop
        )
        if thumbnail.isAnimated,
           let frames { picture.animation = await GIFFrames.decode(thumbnail.data, budget: frames) }
        return picture
    }

    /// The frames of a card's GIF, decoded behind `GIFDecodeGate` so a fast scroll decodes only a few at a time.
    @MainActor
    static func gifFrames(
        itemID: UUID, byteSize: Int = 0, container: ModelContainer?, budget: GIFFrames.Budget
    ) async
    -> GIFFrames.Animation? {
        let cacheKey = "\(itemID.uuidString):\(byteSize):\(budget.maxPixel)" as NSString
        if let cached = animationCache.object(forKey: cacheKey) {
            return cached.animation
        }
        guard let container else { return nil }
        let service = await ThumbnailServices.shared.service(for: container)
        guard let thumbnail = await service.thumbnail(for: itemID, maxPixel: cardPixel), thumbnail.isAnimated else {
            return nil
        }
        guard let decoded = await GIFDecodeGate.shared.run({
            await GIFFrames.decode(thumbnail.data, budget: budget)
        }), !Task.isCancelled else { return nil }
        animationCache.setObject(BoxedAnimation(decoded), forKey: cacheKey, cost: decoded.byteCost)
        return decoded
    }

    @concurrent
    static func linkMedia(for itemID: UUID) async -> (image: UIImage?, isAnimated: Bool) {
        guard let data = LinkPreviewImageStore().load(for: itemID) else { return (nil, false) }
        return await (decode(data), data.isGIF)
    }

    @MainActor
    static func linkGIFFrames(
        for itemID: UUID, contentHash: String = "", budget: GIFFrames.Budget
    ) async
    -> GIFFrames.Animation? {
        let cacheKey = "link:\(itemID.uuidString):\(contentHash):\(budget.maxPixel)" as NSString
        if let cached = animationCache.object(forKey: cacheKey) {
            return cached.animation
        }
        guard let data = await loadLinkPreviewBytes(for: itemID), data.isGIF else { return nil }
        guard let decoded = await GIFDecodeGate.shared.run({
            await GIFFrames.decode(data, budget: budget)
        }) else { return nil }
        animationCache.setObject(BoxedAnimation(decoded), forKey: cacheKey, cost: decoded.byteCost)
        return decoded
    }

    @concurrent
    private static func loadLinkPreviewBytes(for itemID: UUID) async -> Data? {
        LinkPreviewImageStore().load(for: itemID)
    }

    @concurrent
    static func linkPicture(for itemID: UUID) async -> UIImage? {
        guard let data = LinkPreviewImageStore().load(for: itemID) else { return nil }
        return await decode(data)
    }

    @concurrent
    static func decode(_ data: Data) async -> UIImage? {
        await UIImage(data: data)?.byPreparingForDisplay()
    }

    /// Decodes directly to a downsampled `CGImage` + `byPreparingForDisplay()`, avoiding full-resolution bitmap
    /// allocation, and optionally pre-renders a 12 px ambient backdrop in memory (I1, X2).
    @concurrent
    static func decode(
        _ data: Data,
        maxPixel: Int,
        makesBackdrop: Bool
    ) async
    -> (image: UIImage, backdrop: UIImage?)? {
        if let cgImage = ImageDownsampler.thumbnailCGImage(from: data, maxPixel: maxPixel) {
            let backdrop: UIImage? = if makesBackdrop, let bg = ImageDownsampler.ambientBackdrop(from: cgImage) {
                UIImage(cgImage: bg)
            } else {
                nil
            }
            let raw = UIImage(cgImage: cgImage)
            let prepared = await raw.byPreparingForDisplay() ?? raw
            return (prepared, backdrop)
        }
        guard let fallback = await UIImage(data: data)?.byPreparingForDisplay() else { return nil }
        return (fallback, nil)
    }
}

/// Bounds concurrent cache-miss thumbnail decodes while the library grid is actively scrolling so fast flicks stay
/// smooth without blocking cache hits or leaking permits on cancellation (I1).
actor ScrollDecodeLimiter {
    static let shared = ScrollDecodeLimiter()
    static let highVelocityThreshold: CGFloat = 3000
    static let settleVelocityThreshold: CGFloat = 1800

    private let settleDelay: Duration
    private let sequenceCounter = Mutex<UInt64>(0)
    private var lastScrollingSequence: UInt64 = 0
    private var lastVelocitySequence: UInt64 = 0
    private var isScrolling = false
    private var isHighVelocity = false
    private var settleGeneration: UInt64 = 0
    private var settleTask: Task<Void, Never>?
    private var inFlight = 0
    private var nextWaiterID: UInt64 = 0
    private var waiters: [(id: UInt64, continuation: CheckedContinuation<Bool, Never>)] = []

    init(settleDelay: Duration = .milliseconds(120)) {
        self.settleDelay = settleDelay
    }

    var currentLimit: Int {
        limit
    }

    private var limit: Int {
        if isHighVelocity { return 0 }
        return isScrolling ? 2 : 6
    }

    private nonisolated func nextSequence() -> UInt64 {
        sequenceCounter.withLock { value in
            value &+= 1
            return value
        }
    }

    nonisolated func setScrolling(_ scrolling: Bool) {
        let seq = nextSequence()
        Task { await updateScrolling(scrolling, sequence: seq) }
    }

    nonisolated func setScrollVelocity(_ pointsPerSecond: CGFloat) {
        let seq = nextSequence()
        Task { await updateScrollVelocity(pointsPerSecond, sequence: seq) }
    }

    nonisolated func releaseSoon() {
        Task { await release() }
    }

    func updateScrolling(_ scrolling: Bool, sequence: UInt64? = nil) {
        if let sequence {
            guard sequence >= lastScrollingSequence else { return }
            lastScrollingSequence = sequence
            lastVelocitySequence = max(lastVelocitySequence, sequence)
        }
        isScrolling = scrolling
        if !scrolling {
            isHighVelocity = false
            settleGeneration &+= 1
            settleTask?.cancel()
            settleTask = nil
        }
        drainWaiters()
    }

    func updateScrollVelocity(_ pointsPerSecond: CGFloat, sequence: UInt64? = nil) {
        if let sequence {
            guard sequence >= lastVelocitySequence else { return }
            lastVelocitySequence = sequence
        }
        guard isScrolling else { return }
        let speed = abs(pointsPerSecond)
        guard speed.isFinite else { return }
        if speed > Self.highVelocityThreshold {
            isHighVelocity = true
            settleGeneration &+= 1
            let generation = settleGeneration
            settleTask?.cancel()
            let delay = settleDelay
            settleTask = Task { [weak self] in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
                await self?.settleHighVelocity(generation: generation)
            }
        } else if speed <= Self.settleVelocityThreshold, isHighVelocity {
            isHighVelocity = false
            settleGeneration &+= 1
            settleTask?.cancel()
            settleTask = nil
            drainWaiters()
        }
    }

    private func settleHighVelocity(generation: UInt64) {
        guard settleGeneration == generation else { return }
        isHighVelocity = false
        settleTask = nil
        drainWaiters()
    }

    /// Plain non-observable velocity estimator driven from `onScrollGeometryChange` without triggering SwiftUI
    /// view invalidations.
    @MainActor
    final class VelocityTracker {
        private var lastOffset: CGFloat?
        private var lastInstant: ContinuousClock.Instant?
        var isActivelyScrolling = false
        private(set) var lastVelocity: CGFloat = 0

        func sample(offset: CGFloat, now: ContinuousClock.Instant = .now) -> CGFloat? {
            guard isActivelyScrolling else { return nil }
            guard let previousOffset = lastOffset, let previousInstant = lastInstant else {
                lastOffset = offset
                lastInstant = now
                return nil
            }
            let elapsed = previousInstant.duration(to: now)
            let dt = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) * 1e-18
            guard dt > 0.001 else { return nil }
            lastOffset = offset
            lastInstant = now
            let velocity = abs(offset - previousOffset) / CGFloat(dt)
            lastVelocity = velocity
            return velocity
        }

        func reset() {
            isActivelyScrolling = false
            lastOffset = nil
            lastInstant = nil
            lastVelocity = 0
        }
    }

    func acquire() async -> Bool {
        if Task.isCancelled { return false }
        if inFlight < limit {
            inFlight += 1
            return true
        }
        nextWaiterID &+= 1
        let waiterID = nextWaiterID
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                } else if inFlight < limit {
                    inFlight += 1
                    continuation.resume(returning: true)
                } else {
                    waiters.append((waiterID, continuation))
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(id: waiterID) }
        }
    }

    private func cancelWaiter(id: UInt64) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let removed = waiters.remove(at: index)
        removed.continuation.resume(returning: false)
    }

    private func release() {
        inFlight = max(0, inFlight - 1)
        drainWaiters()
    }

    private func drainWaiters() {
        while inFlight < limit, !waiters.isEmpty {
            let next = waiters.removeFirst()
            inFlight += 1
            next.continuation.resume(returning: true)
        }
    }
}

struct ClipThumbnail: View {
    let itemID: UUID
    let byteSize: Int
    let maxPixel: Int
    var accessibilityText: String?
    @Environment(MobileAppState.self) private var appState
    @State private var picture: CardMedia.Picture?

    var body: some View {
        Group {
            if let animation = picture?.animation, !Motion.reduceMotion {
                AnimatedPicture(animation: animation, fills: false)
                    .aspectRatio(picture.map { $0.image.size.width / max(1, $0.image.size.height) }, contentMode: .fit)
            } else if let image = picture?.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Color.secondary.opacity(0.12)
                    .overlay { Image(systemName: "photo").foregroundStyle(.secondary) }
            }
        }
        .modifier(PictureAccessibility(text: accessibilityText))
        .task(id: "\(itemID.uuidString):\(byteSize)") {
            let loaded = await PictureLoadRetry.load(mayRetry: { !appState.isHistoryLockedNow() }, attempt: {
                await CardMedia.picture(
                    itemID: itemID, byteSize: byteSize, container: appState.historyContainer, maxPixel: maxPixel,
                    frames: Motion.reduceMotion ? nil : .detail
                )
            })
            // A load replaced by a newer one may end after it, and would take the newer picture away.
            guard !Task.isCancelled else { return }
            picture = loaded
        }
    }
}

private struct PictureAccessibility: ViewModifier {
    let text: String?

    func body(content: Content) -> some View {
        if let text {
            content.accessibilityElement(children: .ignore).accessibilityLabel(text).accessibilityAddTraits(.isImage)
        } else {
            content.accessibilityHidden(true)
        }
    }
}
