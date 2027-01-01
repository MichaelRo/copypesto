// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Thumbnail cache")
@MainActor
struct ThumbnailCacheTests {
    private func image(side: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: side, height: side))
    }

    @Test("a picture that was stored comes back for the same clip and not for another")
    func storeAndFind() {
        let cache = ThumbnailCache()
        let id = UUID()
        cache.store(.init(image: image(side: 10), isAnimated: true, byteSize: 7), for: id)

        #expect(cache.entry(for: id, byteSize: 7)?.isAnimated == true)
        #expect(cache.entry(for: UUID(), byteSize: 7) == nil)
    }

    @Test("clearing forgets every picture")
    func clearForgets() {
        let cache = ThumbnailCache()
        let ids = (0..<5).map { _ in UUID() }
        for id in ids {
            cache.store(.init(image: image(side: 10), isAnimated: false, byteSize: 7), for: id)
        }

        cache.clear()

        #expect(ids.allSatisfy { cache.entry(for: $0, byteSize: 7) == nil })
    }

    @Test("the byte limit keeps memory bounded: far more pictures than fit do not all stay")
    func byteLimitEvicts() {
        let cache = ThumbnailCache(byteLimit: 400_000, countLimit: 600)
        let ids = (0..<40).map { _ in UUID() }
        for id in ids {
            cache.store(.init(image: image(side: 100), isAnimated: false, byteSize: 7), for: id)
        }

        let kept = ids.count(where: { cache.entry(for: $0, byteSize: 7) != nil })
        #expect(kept < ids.count)
        #expect(kept > 0)
    }

    @Test("a still picture that has become its GIF is not served from the cache")
    func staleSizeIsNotOffered() {
        let cache = ThumbnailCache()
        let id = UUID()
        cache.store(.init(image: image(side: 10), isAnimated: false, byteSize: 7), for: id)

        #expect(cache.entry(for: id, byteSize: 7) != nil)
        #expect(cache.entry(for: id, byteSize: 9) == nil)
    }

    @Test("the default cache keeps at most 48 MB of 480-pixel thumbnails, so scrolling over pictures stays in budget")
    func defaultCacheHoldsAtMost48MB() {
        let cache = ThumbnailCache()
        let ids = (0..<300).map { _ in UUID() }
        for id in ids {
            cache.store(
                .init(image: NSImage(size: NSSize(width: 480, height: 300)), isAnimated: false, byteSize: 7), for: id
            )
        }

        let kept = ids.count(where: { cache.entry(for: $0, byteSize: 7) != nil })
        #expect(kept * 480 * 300 * 4 <= 50 * 1024 * 1024, "kept \(kept) thumbnails")
        #expect(kept > 20, "the cache must still hold more than a screen of cards")
    }

    @Test("removing one clip forgets only that clip")
    func removeForgetsOnlyTarget() {
        let cache = ThumbnailCache()
        let first = UUID()
        let second = UUID()
        cache.store(.init(image: image(side: 10), isAnimated: false, byteSize: 7), for: first)
        cache.store(.init(image: image(side: 10), isAnimated: false, byteSize: 7), for: second)

        cache.remove(for: first)

        #expect(cache.entry(for: first, byteSize: 7) == nil)
        #expect(cache.entry(for: second, byteSize: 7) != nil)
    }

    private final class GatedDecoder: MediaDecodeBackend, @unchecked Sendable {
        // Protected by NSLock for test synchronization between decode task and test driver.
        private let lock = NSLock()
        private var startedContinuation: CheckedContinuation<Void, Never>?
        private var resumeContinuation: CheckedContinuation<Data?, Never>?
        private var hasStarted = false
        private var callCount = 0

        var calls: Int {
            lock.withLock { callCount }
        }

        func waitUntilStarted() async {
            await withCheckedContinuation { cont in
                let alreadyStarted = lock.withLock {
                    if hasStarted { return true }
                    startedContinuation = cont
                    return false
                }
                if alreadyStarted { cont.resume() }
            }
        }

        func finish(with data: Data?) {
            let cont = lock.withLock { () -> CheckedContinuation<Data?, Never>? in
                let current = resumeContinuation
                resumeContinuation = nil
                return current
            }
            cont?.resume(returning: data)
        }

        private let secondCallResult: Data?

        init(secondCallResult: Data? = nil) {
            self.secondCallResult = secondCallResult
        }

        func thumbnailPNG(from _: Data, maxPixel _: Int) async -> Data? {
            let count = lock.withLock {
                callCount += 1
                return callCount
            }
            if count > 1 { return secondCallResult }
            return await withCheckedContinuation { cont in
                let started = lock.withLock { () -> CheckedContinuation<Void, Never>? in
                    resumeContinuation = cont
                    hasStarted = true
                    let waiting = startedContinuation
                    startedContinuation = nil
                    return waiting
                }
                started?.resume()
            }
        }

        func thumbnailJPEG(from _: Data, maxPixel _: Int, maxBytes _: Int) async -> Data? {
            nil
        }

        func snapshotThumbnail(
            from _: Data,
            maxPixel _: Int,
            maxBytes _: Int,
            keepsTransparency _: Bool
        ) async
        -> Data? {
            nil
        }

        func animatedGIF(from _: Data, maxPixel _: Int, maxFrames _: Int) async -> Data? {
            nil
        }

        func svgThumbnailPNG(from _: Data, maxPixel _: Int) async -> Data? {
            nil
        }

        func pixelDimensions(of _: Data) async -> (width: Int, height: Int)? {
            nil
        }

        func opensAsPDF(_: Data, maxBytes _: Int) async -> Bool {
            false
        }

        func boundedPNG(from _: Data, maxPixel _: Int) async -> Data? {
            nil
        }

        func pictureSignals(from _: Data) async -> PictureSignals? {
            nil
        }

        func screeningFrames(from _: Data, maxPixel _: Int, maxFrames _: Int) async -> [Data]? {
            nil
        }

        func ingestProbe(from _: Data, readingSignals _: Bool) async -> MediaIngestProbe? {
            nil
        }
    }

    @Test("invalidating or clearing during an in-flight decode prevents stale bytes from refilling the cache")
    func whenThumbnailInvalidatedDuringDecode_thenLateResultDoesNotRefillCache() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())
        let png = try #require(ImageDownsampler.thumbnailPNG(from: SeedFixtures.animatedGIFData(side: 8), maxPixel: 8))
        let id = UUID()
        try await service.ingest(
            PasteboardCapture(
                typeIdentifier: "public.png", payload: png, timestamp: .now, contentHash: png.sha256Hex
            ),
            preferredItemID: id
        )
        await service.waitForBackgroundWork()

        let decoder = GatedDecoder()
        let thumbService = ThumbnailService(modelContainer: container)

        await ThumbnailService.$taskScope.withValue(.init()) {
            await MediaDecoding.$taskOverride.withValue(decoder) {
                let inflight = Task { await thumbService.thumbnail(for: id, maxPixel: 480) }
                await decoder.waitUntilStarted()
                ThumbnailService.invalidate(id: id)
                decoder.finish(with: png)
                _ = await inflight.value

                // Next request must miss the cache and call the decoder a second time (returning nil).
                let second = await thumbService.thumbnail(for: id, maxPixel: 480)
                #expect(second == nil)
                #expect(decoder.calls == 2)
            }
        }
    }

    @Test("a retryable clearAll during an in-flight decode retries once and caches the surviving clip's thumbnail")
    func whenRetryableClearAllRacesSurvivingClipDecode_thenRetriesOnceAndCachesThumbnail() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())
        let png = try #require(ImageDownsampler.thumbnailPNG(from: SeedFixtures.animatedGIFData(side: 8), maxPixel: 8))
        let id = UUID()
        try await service.ingest(
            PasteboardCapture(
                typeIdentifier: "public.png", payload: png, timestamp: .now, contentHash: png.sha256Hex
            ),
            preferredItemID: id
        )
        await service.waitForBackgroundWork()

        let decoder = GatedDecoder(secondCallResult: png)
        let thumbService = ThumbnailService(modelContainer: container)

        await ThumbnailService.$taskScope.withValue(.init()) {
            await MediaDecoding.$taskOverride.withValue(decoder) {
                let inflight = Task { await thumbService.thumbnail(for: id, maxPixel: 480) }
                await decoder.waitUntilStarted()
                ThumbnailService.clearAll(allowRetry: true)
                decoder.finish(with: png)
                let result = await inflight.value
                #expect(result?.data == png)
                #expect(decoder.calls == 2)

                let cached = await thumbService.thumbnail(for: id, maxPixel: 480)
                #expect(cached?.data == png)
                #expect(decoder.calls == 2)
            }
        }
    }

    @Test("a card whose clip changed while its picture was being made gets the picture on the next try")
    func whenInvalidationRacesACardsLoad_thenTheRetryGetsThePicture() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())
        let png = try #require(ImageDownsampler.thumbnailPNG(from: SeedFixtures.animatedGIFData(side: 8), maxPixel: 8))
        let id = UUID()
        try await service.ingest(
            PasteboardCapture(
                typeIdentifier: "public.png", payload: png, timestamp: .now, contentHash: png.sha256Hex
            ),
            preferredItemID: id
        )
        await service.waitForBackgroundWork()

        let decoder = GatedDecoder(secondCallResult: png)
        let thumbService = ThumbnailService(modelContainer: container)
        await ThumbnailService.$taskScope.withValue(.init()) {
            await MediaDecoding.$taskOverride.withValue(decoder) {
                let card = Task {
                    await PictureLoadRetry.load(delays: [.milliseconds(1)]) {
                        await thumbService.thumbnail(for: id, maxPixel: 480)
                    }
                }
                await decoder.waitUntilStarted()
                ThumbnailService.invalidate(id: id)
                decoder.finish(with: png)
                #expect(await card.value?.data == png)
                #expect(decoder.calls == 2)
            }
        }
    }

    @Test("a lock purge clearAll during an in-flight decode never retries or refills the cache")
    func whenLockPurgeClearAllRacesDecode_thenDoesNotRetryOrRefillCache() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())
        let png = try #require(ImageDownsampler.thumbnailPNG(from: SeedFixtures.animatedGIFData(side: 8), maxPixel: 8))
        let id = UUID()
        try await service.ingest(
            PasteboardCapture(
                typeIdentifier: "public.png", payload: png, timestamp: .now, contentHash: png.sha256Hex
            ),
            preferredItemID: id
        )
        await service.waitForBackgroundWork()

        let decoder = GatedDecoder(secondCallResult: png)
        let thumbService = ThumbnailService(modelContainer: container)

        await ThumbnailService.$taskScope.withValue(.init()) {
            await MediaDecoding.$taskOverride.withValue(decoder) {
                let inflight = Task { await thumbService.thumbnail(for: id, maxPixel: 480) }
                await decoder.waitUntilStarted()
                ThumbnailService.clearAll()
                decoder.finish(with: png)
                let result = await inflight.value
                #expect(result == nil)
                #expect(decoder.calls == 1)
            }
        }
    }
}
