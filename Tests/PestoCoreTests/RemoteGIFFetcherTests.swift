// SPDX-License-Identifier: MIT
import Foundation
import Synchronization
import Testing
@testable import PestoCore
@testable import PestoCoreNetworking

@Suite("The fetch behind a browser's Copy Image follows the Link Previews switch")
struct RemoteGIFFetcherTests {
    private actor Counter {
        private(set) var value = 0
        private(set) var peak = 0
        private var active = 0

        func bump() {
            value += 1
        }

        func waitUntil(atLeast target: Int, timeout: Duration = .seconds(5)) async -> Bool {
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: timeout)
            while value < target {
                if clock.now >= deadline { return false }
                try? await Task.sleep(for: .milliseconds(5))
            }
            return true
        }

        func download() async -> Data {
            active += 1
            peak = max(peak, active)
            value += 1
            try? await Task.sleep(for: .milliseconds(20))
            active -= 1
            return Data("GIF89a".utf8)
        }
    }

    private func fetch(
        _ address: String, enabled: Bool, locked: Bool, counter: Counter
    ) async throws
    -> Data? {
        let fetcher = RemoteGIFFetcher.make(
            isHistoryLocked: { locked }, isEnabled: { enabled },
            download: { _ in
                await counter.bump()
                return Data("GIF89a".utf8)
            }
        )
        return try await fetcher(#require(URL(string: address)))
    }

    @Test("on, unlocked and a public address: the picture is downloaded")
    func whenAllowed_thenDownloaded() async throws {
        let counter = Counter()
        #expect(try await fetch("https://media.example.com/a.gif", enabled: true, locked: false, counter: counter) !=
            nil)
        #expect(await counter.value == 1)
    }

    @Test("switched off, locked or a private address: no request at all")
    func whenNotAllowed_thenNoRequest() async throws {
        let counter = Counter()
        #expect(try await fetch("https://media.example.com/a.gif", enabled: false, locked: false, counter: counter) ==
            nil)
        #expect(try await fetch("https://media.example.com/a.gif", enabled: true, locked: true, counter: counter) ==
            nil)
        #expect(try await fetch("http://192.168.1.2/a.gif", enabled: true, locked: false, counter: counter) == nil)
        #expect(await counter.value == 0)
    }

    @Test("simultaneous requests and a re-copy reuse one download for the same image address")
    func whenTheSameBrowserPictureIsCopiedRepeatedly_thenItDownloadsOnce() async throws {
        let counter = Counter()
        let address = try #require(URL(string: "https://coalescing.example.com/\(UUID()).gif"))
        let fetch = RemoteGIFFetcher.make(isHistoryLocked: { false }, isEnabled: { true }, download: { _ in
            await counter.bump()
            try? await Task.sleep(for: .milliseconds(30))
            return Data("GIF89a".utf8)
        })
        async let first = fetch(address)
        async let second = fetch(address)
        let results = await [first, second, fetch(address)]
        #expect(results.allSatisfy { $0 == Data("GIF89a".utf8) })
        #expect(await counter.value == 1)
    }

    @Test("a failed browser image download cools down before another copy can try it again")
    func whenTheImageRequestFails_thenRepeatingTheCopyDoesNotRetry() async throws {
        let counter = Counter()
        let address = try #require(URL(string: "https://cooldown.example.com/\(UUID()).gif"))
        let fetch = RemoteGIFFetcher.make(isHistoryLocked: { false }, isEnabled: { true }, download: { _ in
            await counter.bump()
            return nil
        })
        #expect(await fetch(address) == nil)
        #expect(await fetch(address) == nil)
        #expect(await counter.value == 1)
    }

    @MainActor
    @Test("browser pictures share the preview concurrency limit across different hosts")
    func whenManyImagesAreRequested_thenOnlyThreeRunAtOnce() async throws {
        let counter = Counter()
        let budget = URLMetadataFetcher(linkPreviewCache: nil)
        let fetch = RemoteGIFFetcher.make(
            isHistoryLocked: { false }, isEnabled: { true }, requestBudget: budget,
            download: { _ in await counter.download() }
        )
        let addresses = try (0..<8).map { try #require(URL(string: "https://host\($0).example.com/picture.gif")) }
        await withTaskGroup(of: Data?.self) { group in
            for url in addresses {
                group.addTask { await fetch(url) }
            }
            for await result in group {
                #expect(result != nil)
            }
        }
        #expect(await counter.value == addresses.count)
        #expect(await counter.peak == URLMetadataFetcher.maxConcurrentFetches)
    }

    /// Holds a request at its host's turn until the test lets it go, so no real interval can run out under load.
    private final class HostTurn: Sendable {
        private let reached = AsyncStream<Void>.makeStream()
        private let left = AsyncStream<Bool>.makeStream()
        private let opens = AsyncStream<Void>.makeStream()

        func wait(_: Duration) async throws {
            reached.continuation.yield(())
            var signal = opens.stream.makeAsyncIterator()
            _ = await signal.next()
            left.continuation.yield(Task.isCancelled)
            try Task.checkCancellation()
        }

        func untilReached() async {
            var signal = reached.stream.makeAsyncIterator()
            _ = await signal.next()
        }

        func open() {
            opens.continuation.yield(())
        }

        /// Whether the request was canceled while it waited.
        func untilLeft() async -> Bool? {
            var signal = left.stream.makeAsyncIterator()
            return await signal.next()
        }
    }

    @MainActor
    private func sameHostFetch(
        turn: HostTurn, downloads: Counter, isLocked: @escaping @Sendable () -> Bool = { false }
    )
        -> @Sendable (URL) async -> Data?
    {
        let budget = URLMetadataFetcher(linkPreviewCache: nil, hostInterval: .seconds(60), waitForHost: turn.wait)
        return RemoteGIFFetcher.make(
            isHistoryLocked: { isLocked() }, isEnabled: { true }, requestBudget: budget,
            download: { _ in await downloads.download() }
        )
    }

    @MainActor
    @Test("a browser picture waiting behind another request to the same host stops if history locks")
    func whenTheHistoryLocksWhileAnImageWaits_thenTheRequestNeverStarts() async throws {
        let downloads = Counter()
        let turn = HostTurn()
        let locked = Mutex(false)
        let fetch = sameHostFetch(turn: turn, downloads: downloads) { locked.withLock { $0 } }
        let host = "https://same-host.example.com"
        let first = try #require(URL(string: "\(host)/first.gif"))
        let second = try #require(URL(string: "\(host)/second.gif"))
        #expect(await fetch(first) != nil)
        async let waiting = fetch(second)
        await turn.untilReached()
        locked.withLock { $0 = true }
        turn.open()
        #expect(await waiting == nil)
        #expect(await downloads.value == 1)
    }

    @MainActor
    @Test("canceling the only copy waiting for a host skips the request")
    func whenTheLastCopyIsCanceled_thenItsQueuedDownloadNeverStarts() async throws {
        let downloads = Counter()
        let turn = HostTurn()
        let fetch = sameHostFetch(turn: turn, downloads: downloads)
        let warm = try #require(URL(string: "https://cancel.example.com/warm.gif"))
        let next = try #require(URL(string: "https://cancel.example.com/next.gif"))
        #expect(await fetch(warm) != nil)
        let waiting = Task { await fetch(next) }
        await turn.untilReached()
        waiting.cancel()
        #expect(await waiting.value == nil)
        turn.open()
        #expect(await turn.untilLeft() == true, "the queued request was not canceled with its last copy")
        #expect(await downloads.value == 1)
    }

    @MainActor
    @Test("canceling one copy leaves a shared download available to the other copy")
    func whenOneOfTwoCopiesIsCanceled_thenTheOtherReceivesTheDownload() async throws {
        let downloads = Counter()
        let checks = Counter()
        let turn = HostTurn()
        let budget = URLMetadataFetcher(linkPreviewCache: nil, hostInterval: .seconds(60), waitForHost: turn.wait)
        let fetch = RemoteGIFFetcher.make(isHistoryLocked: {
            await checks.bump()
            return false
        }, isEnabled: { true }, requestBudget: budget, download: { _ in await downloads.download() })
        let warm = try #require(URL(string: "https://share.example.com/warm.gif"))
        let next = try #require(URL(string: "https://share.example.com/next.gif"))
        #expect(await fetch(warm) != nil)
        let before = await checks.value
        let first = Task { await fetch(next) }
        await turn.untilReached()
        let second = Task { await fetch(next) }
        #expect(await checks.waitUntil(atLeast: before + 3))
        first.cancel()
        #expect(await first.value == nil)
        turn.open()
        #expect(await second.value != nil)
        #expect(await downloads.value == 2)
    }

    @MainActor
    @Test("remote picture outcomes stay cached for at least 10 minutes to avoid repeated host hits")
    func whenRemoteOutcomeTTLChecked_thenAtLeastTenMinutes() {
        #expect(URLMetadataFetcher.remoteOutcomeTTL >= .seconds(600))
    }

    @MainActor
    @Test("a rate-limited or blocked remote picture puts the host into cooldown")
    func whenRemotePictureRateLimited_thenHostEntersCooldown() async throws {
        let budget = URLMetadataFetcher(linkPreviewCache: nil)
        let address = try #require(URL(string: "https://ratelimited-\(UUID()).example.com/clip.gif"))
        let host = try #require(address.host?.lowercased())
        let data = await budget.fetchRemotePictureOutcome(
            from: address,
            mayFetch: { true },
            download: { _ in .failure(.rateLimited(statusCode: 429, retryAfter: 120)) }
        )
        #expect(data == nil)
        #expect(budget.isHostInCooldown(host))
    }

    @MainActor
    @Test("downloading a GIF larger than the memory cache cap does not evict smaller cached outcomes")
    func whenOversizedRemoteGIFDownloaded_thenSmallerCachedOutcomesSurvive() async throws {
        let budget = URLMetadataFetcher(linkPreviewCache: nil)
        let smallURL = try #require(URL(string: "https://cache-keep-\(UUID()).example.com/small.gif"))
        let largeURL = try #require(URL(string: "https://cache-big-\(UUID()).example.com/large.gif"))
        let smallData = Data(repeating: 0x47, count: 128)
        let largeData = Data(repeating: 0x47, count: URLMetadataFetcher.maxRemoteOutcomeCacheBytes + 1)
        let smallCalls = Counter()

        let firstSmall = await budget.fetchRemotePictureOutcome(
            from: smallURL,
            mayFetch: { true },
            download: { _ in
                await smallCalls.bump()
                return .success(smallData)
            }
        )
        #expect(firstSmall == smallData)
        #expect(await smallCalls.value == 1)

        let fetchedLarge = await budget.fetchRemotePictureOutcome(
            from: largeURL,
            mayFetch: { true },
            download: { _ in .success(largeData) }
        )
        #expect(fetchedLarge == largeData)

        let secondSmall = await budget.fetchRemotePictureOutcome(
            from: smallURL,
            mayFetch: { true },
            download: { _ in
                await smallCalls.bump()
                return .success(smallData)
            }
        )
        #expect(secondSmall == smallData)
        #expect(await smallCalls.value == 1)
    }
}
