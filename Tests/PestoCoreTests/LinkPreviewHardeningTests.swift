// SPDX-License-Identifier: MIT
import Foundation
import Synchronization
import Testing
@testable import PestoCore
@testable import PestoCoreNetworking

private final class HardeningStubURLProtocol: URLProtocol {
    struct StubResponse {
        var status = 200
        var headers: [String: String] = ["Content-Type": "text/html; charset=utf-8"]
        var chunks: [Data] = []
        var expectedContentLength: Int64?
        var redirectTo: URL?
    }

    static let handler = Mutex<(@Sendable (URLRequest) -> StubResponse)?>(nil)
    static let requestedURLs = Mutex<[URL]>([])

    override static func canInit(with _: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else { return }
        Self.requestedURLs.withLock { $0.append(url) }
        let stub = Self.handler.withLock { $0?(request) } ?? StubResponse(status: 404)
        if let target = stub.redirectTo {
            var headers = stub.headers
            headers["Location"] = target.absoluteString
            if let response = HTTPURLResponse(
                url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: headers
            ) {
                client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
            }
            return
        }
        var headers = stub.headers
        if let expected = stub.expectedContentLength {
            headers["Content-Length"] = "\(expected)"
        }
        if let response = HTTPURLResponse(
            url: url, statusCode: stub.status, httpVersion: "HTTP/1.1", headerFields: headers
        ) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        for chunk in stub.chunks {
            client?.urlProtocol(self, didLoad: chunk)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Link preview hardening, early-stop SSRF safety, and anti-CAPTCHA guards", .serialized)
struct LinkPreviewHardeningTests {
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HardeningStubURLProtocol.self]
        return URLSession(configuration: config)
    }()

    @Test("prefixUntilHeadEnd succeeds on a 107 KB+ HTML page (like copypesto.net) and stops at </head>")
    func whenHTMLBodyExceedsLimitWithHeadAtStart_thenStopsEarlyAndReturnsHead() async throws {
        let head = Data(
            """
            <!DOCTYPE html><html><head><title>Pesto · Private clipboard manager</title>
            <meta property="og:site_name" content="Pesto">
            <meta property="og:image" content="https://copypesto.net/og.png?v=123"></head>
            """.utf8
        )
        let hugeBody = Data(repeating: 0x41, count: 300_000)
        let url = try #require(URL(string: "https://example.com/pesto-home"))
        HardeningStubURLProtocol.requestedURLs.withLock { $0.removeAll() }
        HardeningStubURLProtocol.handler.withLock {
            $0 = { _ in
                .init(
                    status: 200,
                    chunks: [head, hugeBody],
                    expectedContentLength: Int64(head.count + hugeBody.count)
                )
            }
        }
        let outcome = await BoundedDownload.run(
            request: URLRequest(url: url),
            limit: 64 * 1024,
            mode: .prefixUntilHeadEnd,
            session: session
        )
        guard case let .success(data, _) = outcome else {
            Issue.record("Expected prefix success, got \(outcome)")
            return
        }
        let html = URLMetadataFetcher.decodeLossyUTF8(data)
        #expect(URLMetadataFetcher.extractTitle(from: html) == "Pesto · Private clipboard manager")
        #expect(URLMetadataFetcher.extractSiteName(from: html) == "Pesto")
        #expect(
            URLMetadataFetcher.extractOGImageURL(from: html, baseURL: url)
                == URL(string: "https://copypesto.net/og.png?v=123")
        )
    }

    @Test("prefixUntilHeadEnd detects </head> split across chunk boundaries")
    func whenHeadEndSplitsAcrossChunks_thenStillStopsEarly() {
        var buffer = Data("<html><head><title>Split</title></he".utf8)
        #expect(!BoundedDownload.containsHeadEnd(in: buffer, from: 0))
        let prev = buffer.count
        buffer.append(Data("ad><body>body</body>".utf8))
        #expect(BoundedDownload.containsHeadEnd(in: buffer, from: max(0, prev - 8)))
    }

    @Test("prefixUntilHeadEnd keeps truncated prefix when page exceeds limit without </head>")
    func whenHTMLExceedsLimitWithoutHeadEnd_thenReturnsTruncatedPrefix() async throws {
        let prefix = Data("<html><head><title>Long Head</title>".utf8)
        let padding = Data(repeating: 0x20, count: 20_000)
        let url = try #require(URL(string: "https://example.com/long-head"))
        HardeningStubURLProtocol.handler.withLock {
            $0 = { _ in .init(status: 200, chunks: [prefix, padding]) }
        }
        let outcome = await BoundedDownload.run(
            request: URLRequest(url: url),
            limit: 1024,
            mode: .prefixUntilHeadEnd,
            session: session
        )
        guard case let .success(data, _) = outcome else {
            Issue.record("Expected truncated prefix success, got \(outcome)")
            return
        }
        #expect(data.count == 1024)
        #expect(URLMetadataFetcher.extractTitle(from: URLMetadataFetcher.decodeLossyUTF8(data)) == "Long Head")
    }

    @Test("early stop still fails closed if didFinishCollecting reports a private DNS-rebinding IP")
    func whenEarlyStopTriggersOnPrivateRemoteIP_thenMetricsBlockDropsData() async throws {
        let download = BoundedDownload(limit: 4096, mode: .prefixUntilHeadEnd)
        let url = try #require(URL(string: "https://rebind.example.com/"))
        let dummySession = URLSession(configuration: .ephemeral)
        defer { dummySession.invalidateAndCancel() }
        let task = dummySession.dataTask(with: url)

        let outcomeTask = Task {
            await download.runOutcome(task)
        }
        try await Task.sleep(for: .milliseconds(20))

        let response = try #require(
            HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)
        )
        download.urlSession(dummySession, dataTask: task, didReceive: response) { _ in }
        download.urlSession(
            dummySession,
            dataTask: task,
            didReceive: Data("<html><head><title>Secret</title></head>".utf8)
        )
        // Simulate DNS-rebinding metrics arriving before didCompleteWithError(-999).
        download.recordMetrics(transactions: [(.networkLoad, "127.0.0.1")])
        download.urlSession(
            dummySession,
            task: task,
            didCompleteWithError: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
        )

        let outcome = await outcomeTask.value
        guard case .failure(.ssrfBlocked) = outcome else {
            Issue.record("Expected .ssrfBlocked, got \(outcome)")
            return
        }
    }

    @Test("early stop fails closed if metrics were never collected before completion")
    func whenMetricsNeverCollected_thenFailsClosed() async throws {
        let download = BoundedDownload(limit: 4096, mode: .prefixUntilHeadEnd)
        let url = try #require(URL(string: "https://example.com/"))
        let dummySession = URLSession(configuration: .ephemeral)
        defer { dummySession.invalidateAndCancel() }
        let task = dummySession.dataTask(with: url)

        let outcomeTask = Task {
            await download.runOutcome(task)
        }
        try await Task.sleep(for: .milliseconds(20))

        let response = try #require(
            HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)
        )
        download.urlSession(dummySession, dataTask: task, didReceive: response) { _ in }
        download.urlSession(
            dummySession,
            dataTask: task,
            didReceive: Data("<html><head><title>No Metrics</title></head>".utf8)
        )
        download.urlSession(
            dummySession,
            task: task,
            didCompleteWithError: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
        )

        let outcome = await outcomeTask.value
        guard case .failure(.ssrfBlocked) = outcome else {
            Issue.record("Expected fail-closed .ssrfBlocked when metrics missing, got \(outcome)")
            return
        }
    }

    @Test("allowsRedirect blocks redirects to Google, share.google, search.app, and CAPTCHA pages")
    func whenRedirectLandsOnGoogleOrCaptcha_thenAllowsRedirectIsFalse() async throws {
        let blocked = [
            "https://www.google.com/search?q=pesto",
            "https://www.google.com/sorry/index?continue=https://example.com",
            "https://share.google/abc123",
            "https://search.app/xyz789",
            "https://g.co/kgs/123",
            "https://maps.app.goo.gl/abc",
            "https://accounts.google.com/ServiceLogin",
            "https://encrypted-tbn0.gstatic.com/images?q=tbn:123",
            "https://example.com/cdn-cgi/challenge-platform/h/b"
        ]
        for raw in blocked {
            let url = try #require(URL(string: raw))
            #expect(await !BoundedDownload.allowsRedirect(to: url), "Should block redirect to \(raw)")
        }
    }

    @Test("truncated multibyte UTF-8 and apostrophes in og:title still extract cleanly")
    func whenTruncatedUTF8OrApostropheInMeta_thenExtractsCleanly() throws {
        // Cut right inside the 3-byte UTF-8 sequence of '⇧' (0xE2 0x87 0xA7)
        var bytes = Data(
            (
                #"<html><head><meta property="og:title" content="Pesto's Privacy · Fast" />"#
                    + #"<meta property="og:image" content="/og.png" /></head>"#
            ).utf8
        )
        bytes.append(contentsOf: [0xE2, 0x87])
        let decoded = URLMetadataFetcher.decodeLossyUTF8(bytes)
        #expect(URLMetadataFetcher.extractTitle(from: decoded) == "Pesto's Privacy · Fast")
        let base = try #require(URL(string: "https://copypesto.net/"))
        #expect(URLMetadataFetcher
            .extractOGImageURL(from: decoded, baseURL: base) == URL(string: "https://copypesto.net/og.png"))
    }

    @Test("og:image pointing to Google or gstatic is never fetched")
    func whenOGImagePointsToGoogleOrGstatic_thenImageNotRequested() async throws {
        let pageURL = try #require(URL(string: "https://blog.example.com/post"))
        let html = Data(
            """
            <html><head>
            <meta property="og:title" content="Nice Post" />
            <meta property="og:image" content="https://encrypted-tbn0.gstatic.com/images?q=tbn:ANd9Gc" />
            </head></html>
            """.utf8
        )
        HardeningStubURLProtocol.requestedURLs.withLock { $0.removeAll() }
        HardeningStubURLProtocol.handler.withLock {
            $0 = { _ in .init(status: 200, chunks: [html]) }
        }
        let scraped = await URLMetadataFetcher.scrapePageHead(from: pageURL, session: session)
        #expect(scraped.title == "Nice Post")
        #expect(scraped.ogImageData == nil)
        let requested = HardeningStubURLProtocol.requestedURLs.withLock { $0 }
        #expect(requested == [pageURL])
    }

    @Test("ImageSourceAddress and RemoteGIFFetcher refuse Google Images and gstatic hosts")
    func whenGoogleImageCopied_thenNeverFetchedOverNetwork() async throws {
        let html = #"<img src="https://encrypted-tbn0.gstatic.com/images?q=tbn:123.webp" />"#
        #expect(ImageSourceAddress.animatedPictureURL(inHTML: html) == nil)
        #expect(ImageSourceAddress.imageURL(inHTML: html) == nil)

        let downloads = Mutex(0)
        let fetcher = RemoteGIFFetcher.make(
            isHistoryLocked: { false },
            isEnabled: { true },
            download: { _ in
                downloads.withLock { $0 += 1 }
                return Data([0x47, 0x49, 0x46, 0x38, 0x39, 0x61])
            }
        )
        let gstatic = try #require(URL(string: "https://encrypted-tbn0.gstatic.com/test.gif"))
        let shareGoogle = try #require(URL(string: "https://share.google/abc.gif"))
        #expect(await fetcher(gstatic) == nil)
        #expect(await fetcher(shareGoogle) == nil)
        #expect(downloads.withLock { $0 } == 0)
    }

    @Test("URLCanonicalizer normalizes scheme/host/fragment/tracking while preserving case-sensitive paths")
    func whenEquivalentURLsCanonicalized_thenMatchWithoutCollidingCaseSensitiveIDs() throws {
        let a = try #require(URL(string: "HTTPS://CopyPesto.NET:443?utm_source=hn&fbclid=1#hero"))
        let b = try #require(URL(string: "https://copypesto.net/"))
        #expect(URLCanonicalizer.canonicalize(a) == URLCanonicalizer.canonicalize(b))

        let idUpper = try #require(URL(string: "https://youtu.be/AbCdEf?si=track123"))
        let idLower = try #require(URL(string: "https://youtu.be/abcdef?si=other"))
        #expect(URLCanonicalizer.canonicalize(idUpper) != URLCanonicalizer.canonicalize(idLower))
        #expect(URLCanonicalizer.canonicalize(idUpper).absoluteString == "https://youtu.be/AbCdEf")
    }

    @MainActor
    @Test("HTTP 429 activates per-host circuit breaker and stops hammering the host")
    func whenHostReturns429_thenCircuitBreakerSkipsSubsequentRequests() async throws {
        let page1 = try #require(URL(string: "https://busy.example.com/a"))
        let page2 = try #require(URL(string: "https://busy.example.com/b"))
        HardeningStubURLProtocol.requestedURLs.withLock { $0.removeAll() }
        HardeningStubURLProtocol.handler.withLock {
            $0 = { _ in .init(status: 429, headers: ["Retry-After": "120"]) }
        }
        let fetcher = URLMetadataFetcher(
            isEnabled: { true },
            linkPreviewCache: nil,
            session: session,
            hostInterval: .zero
        )
        await #expect(throws: URLMetadataFetcher.FetchError.self) {
            try await fetcher.fetch(url: page1)
        }
        await #expect(throws: URLMetadataFetcher.FetchError.self) {
            try await fetcher.fetch(url: page2)
        }
        #expect(HardeningStubURLProtocol.requestedURLs.withLock { $0 } == [page1])
    }

    @MainActor
    @Test("transient offline errors do not poison persistent LinkPreviewCache")
    func whenTransientOfflineErrorOccurs_thenNotCachedNegatively() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("transient-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = LinkPreviewCache(fileURL: dir.appendingPathComponent("cache.sealed"))
        let failFirst = Mutex(true)
        let calls = Mutex(0)
        let fetcher = URLMetadataFetcher(
            isEnabled: { true },
            linkPreviewCache: cache,
            hostInterval: .zero,
            loader: { _ in
                calls.withLock { $0 += 1 }
                let shouldFail = failFirst.withLock { current in
                    let previous = current
                    current = false
                    return previous
                }
                if shouldFail {
                    throw URLError(.notConnectedToInternet)
                }
                return URLPreviewResult(title: "Back Online", ogImageData: nil, faviconData: nil, siteName: "Example")
            }
        )
        let url = try #require(URL(string: "https://example.com/flaky"))
        await #expect(throws: URLError.self) { try await fetcher.fetch(url: url) }
        #expect(cache.entry(for: url) == nil)
        let recovered = try await fetcher.fetch(url: url)
        #expect(recovered.title == "Back Online")
        #expect(calls.withLock { $0 } == 2)
    }

    @MainActor
    @Test("canonical-equivalent URLs trigger only one network fetch")
    func whenCanonicalEquivalentURLsFetched_thenOnlyOneFetchRuns() async throws {
        let calls = Mutex(0)
        let fetcher = URLMetadataFetcher(
            isEnabled: { true },
            linkPreviewCache: nil,
            hostInterval: .zero,
            loader: { _ in
                calls.withLock { $0 += 1 }
                return URLPreviewResult(title: "Pesto", ogImageData: nil, faviconData: nil, siteName: "Pesto")
            }
        )
        let u1 = try #require(URL(string: "https://copypesto.net"))
        let u2 = try #require(URL(string: "https://COPYPESTO.NET/#demo"))
        let u3 = try #require(URL(string: "https://copypesto.net/?utm_source=twitter"))
        #expect(try await fetcher.fetch(url: u1).title == "Pesto")
        #expect(try await fetcher.fetch(url: u2).title == "Pesto")
        #expect(try await fetcher.fetch(url: u3).title == "Pesto")
        #expect(calls.withLock { $0 } == 1)
    }

    @MainActor
    @Test("in-memory preview cache stays strictly under maxCachedBytes")
    func whenManyLargePreviewsFetched_thenInMemoryCacheStaysUnderByteBudget() async throws {
        let payload = Data(repeating: 0xAB, count: 1_500_000)
        let fetcher = URLMetadataFetcher(
            isEnabled: { true },
            linkPreviewCache: nil,
            hostInterval: .zero,
            loader: { url in
                URLPreviewResult(title: url.path, ogImageData: payload, faviconData: nil, siteName: "Example")
            }
        )
        for index in 0..<12 {
            let url = try #require(URL(string: "https://example.com/large/\(index)"))
            _ = try await fetcher.fetch(url: url)
        }
        #expect(fetcher.inMemoryCachedBytes <= URLMetadataFetcher.maxCachedBytes)
    }

    @Test("legacy poisoned v1 link clip needs one recovery fetch; v2 clip does not")
    func whenClipHasLegacyEmptyFetchedFlag_thenNeedsRecoveryUntilV2() {
        let poisoned = ClipboardItem(
            type: .url,
            previewText: "https://copypesto.net",
            contentHash: "hash-1",
            byteSize: 21,
            deviceID: "test-device",
            sequenceNumber: 1
        )
        poisoned.linkPreviewFetched = true
        #expect(poisoned.needsLinkPreviewFetch(hasStoredImage: false))
        #expect(!poisoned.needsLinkPreviewFetch(hasStoredImage: true))

        poisoned.linkPreviewVersion = ClipboardItem.currentLinkPreviewVersion
        #expect(!poisoned.needsLinkPreviewFetch(hasStoredImage: false))
    }
}
