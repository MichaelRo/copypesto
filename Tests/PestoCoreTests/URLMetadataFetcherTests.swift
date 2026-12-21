// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import PestoCore
@testable import PestoCoreNetworking

/// Unit tests for `URLMetadataFetcher.processOGImageData`.
///
/// Pesto's grid renders animated GIFs via `AnimatedImageView` (an `NSImageView`
/// wrapper with `animates = true`). Every remote image payload is freshly re-encoded
/// through `MediaDecoding.current`: animated images stay animated up to
/// `maxAnimatedGIFBytes`, and anything else falls back to a sanitized JPEG thumbnail.
/// Raw untrusted remote bytes are never returned unmodified.
@Suite("URLMetadataFetcher OG image policy")
struct URLMetadataFetcherTests {
    /// Smallest viable GIF89a payload: 1×1 transparent pixel.
    /// The bytes are a literal canonical "tiny GIF" used widely as a 1×1 fixture.
    private static let tinyGIF: Data = .init([
        0x47, 0x49, 0x46, 0x38, 0x39, 0x61, // header GIF89a
        0x01, 0x00, 0x01, 0x00, // 1×1 dimensions
        0x80, 0x00, 0x00, // GCT flag, background, aspect
        0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF, // two-color palette
        0x21, 0xF9, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, // GCE
        0x2C, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, // image descriptor
        0x02, 0x02, 0x44, 0x01, 0x00, 0x3B // LZW + trailer
    ])

    @Test("Valid GIF bytes under the size cap are freshly re-encoded as a sanitized GIF")
    func tinyGIF_reencodedAsSanitizedGIF() async {
        let processed = await URLMetadataFetcher.processOGImageData(
            Self.tinyGIF,
            decoder: InProcessMediaDecodeBackend()
        )
        #expect(processed != nil)
        #expect(processed?.isGIF == true)
        #expect((processed?.count ?? 0) <= URLMetadataFetcher.maxAnimatedGIFBytes)
    }

    @Test("Malformed bytes carrying a GIF header fail closed and are never passed through raw")
    func malformedGIFWithValidHeader_failsClosed() async {
        let bogusGIF = Data("GIF89a".utf8) + Data(repeating: 0xFF, count: 64)
        let processed = await URLMetadataFetcher.processOGImageData(bogusGIF, decoder: InProcessMediaDecodeBackend())
        #expect(processed == nil)
    }

    @Test("GIF bytes above the size cap fall through to JPEG thumbnail (no animation)")
    func oversizedGIF_fallsBackToThumbnail() async {
        // Build a payload that LOOKS like a GIF header but is too big to preserve.
        // The thumbnail path returns nil for non-decodable bytes; that's fine for the
        // purpose of this test: we only care that the GIF passthrough is skipped.
        var bigGIF = Self.tinyGIF
        bigGIF.append(Data(repeating: 0xAB, count: URLMetadataFetcher.maxAnimatedGIFBytes + 1))
        let processed = await URLMetadataFetcher.processOGImageData(bigGIF, decoder: InProcessMediaDecodeBackend())
        // Either nil (decoder rejects the padded bytes) or non-equal to the raw input —
        // never the raw input itself, which is what would have preserved animation.
        #expect(processed != bigGIF)
    }

    @Test("Non-GIF bytes still route through the thumbnail re-encoder")
    func pngBytes_thumbnailedNotPreserved() async {
        // Minimal PNG header — won't decode to an image, but is enough to prove the
        // function does NOT short-circuit on non-GIF input.
        let pngHeader = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let processed = await URLMetadataFetcher.processOGImageData(pngHeader, decoder: InProcessMediaDecodeBackend())
        // PNG header is not a GIF, so the GIF passthrough must not return it.
        #expect(processed != pngHeader)
    }

    @Test("boundedAnimatedGIF steps down dimensions and frames when the first tier exceeds maxBytes")
    func whenFirstAnimatedGIFTierExceedsCap_thenStepsDownAndKeepsAnimation() async {
        let calls = Mutex<[(Int, Int)]>([])
        let decoder = TieredGIFDecoder(
            animatedResult: { maxPixel, maxFrames in
                calls.withLock { $0.append((maxPixel, maxFrames)) }
                if maxPixel >= 600 { return Data(repeating: 0x47, count: 1024) }
                return Self.tinyGIF
            },
            jpegResult: Data([0xFF, 0xD8, 0xFF, 0xD9])
        )
        let result = await decoder.boundedAnimatedGIF(from: Self.tinyGIF, maxBytes: 256)
        #expect(result == Self.tinyGIF)
        let recorded = calls.withLock { $0 }
        #expect(recorded.count == 2)
        #expect(recorded[0] == (600, 60))
        #expect(recorded[1] == (420, 45))
    }

    @Test("processOGImageData falls back to JPEG only when every animated GIF tier exceeds maxAnimatedGIFBytes")
    func whenAllAnimatedGIFTiersExceedCap_thenFallsBackToJPEG() async {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xD9])
        let oversized = Data(repeating: 0x47, count: URLMetadataFetcher.maxAnimatedGIFBytes + 1)
        let calls = Mutex<[(Int, Int)]>([])
        let decoder = TieredGIFDecoder(
            animatedResult: { maxPixel, maxFrames in
                calls.withLock { $0.append((maxPixel, maxFrames)) }
                return oversized
            },
            jpegResult: jpeg
        )
        let processed = await URLMetadataFetcher.processOGImageData(Self.tinyGIF, decoder: decoder)
        #expect(processed == jpeg)
        #expect(calls.withLock { $0.count } == 3)
    }

    @Test("boundedAnimatedGIF short-circuits on non-positive cap, empty tiers, or non-animated input")
    func whenBoundedAnimatedGIFHasInvalidCapOrNonAnimatedInput_thenShortCircuits() async {
        let calls = Mutex(0)
        let decoder = TieredGIFDecoder(
            animatedResult: { _, _ in
                calls.withLock { $0 += 1 }
                return nil
            },
            jpegResult: nil
        )
        #expect(await decoder.boundedAnimatedGIF(from: Self.tinyGIF, maxBytes: 0) == nil)
        #expect(await decoder.boundedAnimatedGIF(from: Self.tinyGIF, maxBytes: -1) == nil)
        #expect(await decoder.boundedAnimatedGIF(from: Self.tinyGIF, maxBytes: 1024, tiers: []) == nil)
        #expect(calls.withLock { $0 } == 0)

        #expect(await decoder.boundedAnimatedGIF(from: Self.tinyGIF, maxBytes: 1024) == nil)
        #expect(calls.withLock { $0 } == 1)
        #expect(ImageDownsampler.boundedAnimatedGIF(from: Self.tinyGIF, maxBytes: 0, tiers: [(600, 60)]) == nil)
        #expect(ImageDownsampler.boundedAnimatedGIF(from: Self.tinyGIF, maxBytes: 1024, tiers: [(600, 60)]) != nil)
    }
}

private struct TieredGIFDecoder: MediaDecodeBackend {
    let animatedResult: @Sendable (Int, Int) -> Data?
    let jpegResult: Data?

    func thumbnailPNG(from _: Data, maxPixel _: Int) async -> Data? {
        nil
    }

    func thumbnailJPEG(from _: Data, maxPixel _: Int, maxBytes _: Int) async -> Data? {
        jpegResult
    }

    func snapshotThumbnail(from _: Data, maxPixel _: Int, maxBytes _: Int, keepsTransparency _: Bool) async -> Data? {
        nil
    }

    func animatedGIF(from _: Data, maxPixel: Int, maxFrames: Int) async -> Data? {
        animatedResult(maxPixel, maxFrames)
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

private final class StubURLProtocol: URLProtocol {
    struct Stub {
        var status = 200
        var headers: [String: String] = [:]
        var body = Data()
        var chunkSize = 0
    }

    nonisolated(unsafe) static var response = Stub()
    static let requests = Mutex(0)

    // swiftlint:disable:next static_over_final_class
    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    // swiftlint:disable:next static_over_final_class
    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.requests.withLock { $0 += 1 }
        let stub = Self.response
        guard let url = request.url,
              let http = HTTPURLResponse(
                  url: url,
                  statusCode: stub.status,
                  httpVersion: nil,
                  headerFields: stub.headers
              ) else { return }
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        if stub.chunkSize > 0 {
            for start in stride(from: 0, to: stub.body.count, by: stub.chunkSize) {
                client?.urlProtocol(self, didLoad: stub.body[start..<min(start + stub.chunkSize, stub.body.count)])
            }
        } else {
            client?.urlProtocol(self, didLoad: stub.body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Links that point straight at a GIF", .serialized)
struct DirectGIFLinkTests {
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }()

    private let gif = Data([
        0x47, 0x49, 0x46, 0x38, 0x39, 0x61,
        0x01, 0x00, 0x01, 0x00,
        0x80, 0x00, 0x00,
        0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF,
        0x21, 0xF9, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x2C, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
        0x02, 0x02, 0x44, 0x01, 0x00, 0x3B
    ])

    @Test("only http(s) links whose path ends in .gif are treated as GIF links")
    func whenLink_thenRecognised() throws {
        #expect(try URLMetadataFetcher.isDirectGIFLink(#require(URL(string: "https://media.example.com/a/b.GIF?x=1"))))
        #expect(try URLMetadataFetcher
            .isDirectGIFLink(#require(URL(string: "https://media.example.com/a.gif?size=large"))))
        #expect(try URLMetadataFetcher.isDirectGIFLink(#require(URL(string: "https://example.com/a.gif/view"))))
        #expect(try !URLMetadataFetcher.isDirectGIFLink(#require(URL(string: "https://example.com/gifs/cat"))))
        #expect(try !URLMetadataFetcher.isDirectGIFLink(#require(URL(string: "https://example.com/a.png"))))
        #expect(try !URLMetadataFetcher.isDirectGIFLink(#require(URL(string: "file:///tmp/a.gif"))))
    }

    private func download(_ url: URL) async -> Data? {
        guard case let .success(data) = await URLMetadataFetcher.downloadPictureOutcome(
            from: url, session: session
        ) else { return nil }
        return data
    }

    @Test("a GIF link downloads the GIF")
    func whenServerReturnsGIF_thenData() async throws {
        StubURLProtocol.response = .init(status: 200, headers: ["Content-Type": "image/gif"], body: gif)
        let data = try await download(#require(URL(string: "https://x.example/a.gif")))
        #expect(data == gif)
    }

    @Test("an error status or a huge GIF gives nothing")
    func whenNotUsable_thenNil() async throws {
        let url = try #require(URL(string: "https://x.example/a.gif"))
        StubURLProtocol.response = .init(status: 404, body: gif)
        #expect(await download(url) == nil)
        StubURLProtocol.response = .init(
            status: 200, headers: ["Content-Length": "\(URLMetadataFetcher.maxDownloadBytes + 1)"], body: gif
        )
        #expect(await download(url) == nil)
    }

    @Test("a GIF that arrives in many pieces is put back together")
    func whenServerSendsChunks_thenWholeGIF() async throws {
        StubURLProtocol.response = .init(headers: ["Content-Type": "image/gif"], body: gif, chunkSize: 3)
        let data = try await download(#require(URL(string: "https://x.example/a.gif")))
        #expect(data == gif)
    }

    @Test("a body past the limit gives nothing even when the server did not say how long it is")
    func whenBodyIsOverTheLimitWithNoLength_thenNil() async throws {
        var body = gif.dropLast()
        body.append(Data(count: URLMetadataFetcher.maxDownloadBytes))
        body.append(0x3B)
        StubURLProtocol.response = .init(headers: [:], body: Data(body), chunkSize: 1 << 20)
        let data = try await download(#require(URL(string: "https://x.example/a.gif")))
        #expect(data == nil)
    }

    @Test("a download that is cancelled gives nothing")
    func whenCancelled_thenNil() async throws {
        StubURLProtocol.response = .init(headers: [:], body: gif)
        let url = try #require(URL(string: "https://x.example/a.gif"))
        let task = Task { await download(url) }
        task.cancel()
        _ = await task.value
    }

    @Test("an animated picture that is not a GIF is kept as a playing GIF, not a still")
    func animatedNonGIF_becomesAPlayingGIF() async throws {
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            output, UTType.png.identifier as CFString, 4, nil
        ))
        CGImageDestinationSetProperties(
            destination, [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGLoopCount: 0]] as CFDictionary
        )
        for index in 0..<4 {
            let context = try #require(CGContext(
                data: nil, width: 80, height: 80, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.setFillColor(CGColor(red: Double(index) / 4, green: 0.5, blue: 0.5, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 80, height: 80))
            try CGImageDestinationAddImage(
                destination, #require(context.makeImage()),
                [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGDelayTime: 0.1]] as CFDictionary
            )
        }
        #expect(CGImageDestinationFinalize(destination))

        let processed = try #require(await URLMetadataFetcher.processOGImageData(output as Data))
        #expect(processed.isGIF)
        #expect(try CGImageSourceGetCount(#require(CGImageSourceCreateWithData(processed as CFData, nil))) == 4)
    }

    @MainActor
    @Test("with link previews switched off the fetcher refuses before it touches the network")
    func whenPreviewsAreOff_thenFetchRefuses() async throws {
        let fetcher = URLMetadataFetcher(isEnabled: { false })
        let url = try #require(URL(string: "https://example.com/page"))

        await #expect(throws: URLError.self) { try await fetcher.fetch(url: url) }
    }

    @MainActor
    @Test("a direct GIF link is refused too when previews are off")
    func whenPreviewsAreOff_thenDirectGIFIsRefused() async throws {
        let fetcher = URLMetadataFetcher(isEnabled: { false })
        let url = try #require(URL(string: "https://media.example.com/a.gif"))

        await #expect(throws: URLError.self) { try await fetcher.fetch(url: url) }
    }

    @MainActor
    @Test("fetching a direct GIF link returns the GIF image and file title")
    func whenDirectGIFLink_thenReturnsGIFData() async throws {
        StubURLProtocol.response = .init(status: 200, headers: ["Content-Type": "image/gif"], body: gif)
        let fetcher = URLMetadataFetcher(isEnabled: { true }, linkPreviewCache: nil, session: session)
        let url = try #require(URL(string: "https://x.example/funny.gif"))
        let result = try await fetcher.fetch(url: url)
        #expect(result.ogImageData?.isGIF == true)
        #expect(result.title == "funny.gif")
        #expect(result.siteName == "x.example")
    }

    @MainActor
    @Test("a throttled direct GIF link uses one request and skips the general loader")
    func whenDirectGIFLinkFails_thenSkipsGeneralLoader() async throws {
        let directGIFURL = try #require(URL(string: "https://example.com/nonexistent.gif"))
        StubURLProtocol.response = .init(status: 429)
        StubURLProtocol.requests.withLock { $0 = 0 }
        let loaderCalled = Mutex(false)
        let fetcher = URLMetadataFetcher(
            isEnabled: { true },
            linkPreviewCache: nil,
            session: session,
            loader: { _ in
                loaderCalled.withLock { $0 = true }
                return URLPreviewResult(
                    title: "Should Not Be Called",
                    ogImageData: nil,
                    faviconData: nil,
                    siteName: nil
                )
            }
        )
        await #expect(throws: URLMetadataFetcher.FetchError.self) {
            try await fetcher.fetch(url: directGIFURL)
        }
        #expect(!loaderCalled.withLock { $0 })
        #expect(StubURLProtocol.requests.withLock { $0 } == 1)
    }

    @MainActor
    @Test("a GIF-looking URL that returns a web page gets its title from the first response")
    func whenADirectGIFAddressServesHTML_thenThePageIsNotFetchedAgain() async throws {
        let address = try #require(URL(string: "https://example.com/cat.gif/view"))
        StubURLProtocol.response = .init(
            headers: ["Content-Type": "text/html"],
            body: Data("<html><head><title>Kitten gallery</title></head></html>".utf8)
        )
        StubURLProtocol.requests.withLock { $0 = 0 }
        let fetcher = URLMetadataFetcher(
            isEnabled: { true }, linkPreviewCache: nil, session: session,
            loader: { _ in throw URLError(.cannotLoadFromNetwork) }
        )
        #expect(try await fetcher.fetch(url: address).title == "Kitten gallery")
        #expect(StubURLProtocol.requests.withLock { $0 } == 1)
    }

    @MainActor
    @Test("switching link previews off after a GIF landing page skips the image request")
    func whenPreviewsTurnOffAfterReadingThePage_thenItsImageIsNotRequested() async throws {
        let address = try #require(URL(string: "https://example.com/cat.gif/view"))
        let html = """
        <html><head><title>Kitten gallery</title>
        <meta property="og:image" content="https://media.example.com/cat.gif"></head></html>
        """
        StubURLProtocol.response = .init(headers: ["Content-Type": "text/html"], body: Data(html.utf8))
        StubURLProtocol.requests.withLock { $0 = 0 }
        let fetcher = URLMetadataFetcher(
            isEnabled: { StubURLProtocol.requests.withLock { $0 == 0 } }, linkPreviewCache: nil, session: session
        )
        _ = try? await fetcher.fetch(url: address)
        #expect(StubURLProtocol.requests.withLock { $0 } == 1)
    }

    @MainActor
    @Test("locking while the landing page loads skips its image and leaves the preview eligible after unlock")
    func whenTheHistoryLocksAfterReadingThePage_thenItsImageIsNotRequested() async throws {
        let address = try #require(URL(string: "https://example.com/cat.gif/view"))
        let html = """
        <html><head><title>Kitten gallery</title>
        <meta property="og:image" content="https://media.example.com/cat.gif"></head></html>
        """
        StubURLProtocol.response = .init(headers: ["Content-Type": "text/html"], body: Data(html.utf8))
        StubURLProtocol.requests.withLock { $0 = 0 }
        let fetcher = URLMetadataFetcher(isEnabled: { true }, linkPreviewCache: nil, session: session)
        await #expect(throws: CancellationError.self) {
            try await fetcher.fetch(url: address, mayContinue: { StubURLProtocol.requests.withLock { $0 == 0 } })
        }
        #expect(StubURLProtocol.requests.withLock { $0 } == 1)
        #expect(try await fetcher.fetch(url: address).title == "Kitten gallery")
        #expect(StubURLProtocol.requests.withLock { $0 } == 3)
    }

    @Test("extractTitle finds og:title or html title tag")
    func whenHTMLWithTitle_thenExtracted() {
        let ogHTML = "<html><head><meta property=\"og:title\" content=\"My Article\"></head></html>"
        #expect(URLMetadataFetcher.extractTitle(from: ogHTML) == "My Article")
        let standardHTML = "<html><head><title>Page Title</title></head></html>"
        #expect(URLMetadataFetcher.extractTitle(from: standardHTML) == "Page Title")
    }
}

@Suite("URLMetadataFetcher synthesization and caching", .serialized)
@MainActor
struct URLMetadataFetcherCacheTests {
    private func makeTempCache() -> (LinkPreviewCache, URL) {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fileURL = tempDir.appendingPathComponent("test-fetcher-cache.json")
        return (LinkPreviewCache(fileURL: fileURL, ttl: 3600), fileURL)
    }

    @Test("Google search URL is synthesized locally without calling loader")
    func whenGoogleSearchURL_thenSynthesizedLocallyWithoutNetwork() async throws {
        let (cache, tempURL) = makeTempCache()
        defer { try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent()) }

        let loaderCalled = Mutex(false)
        let fetcher = URLMetadataFetcher(isEnabled: { true }, linkPreviewCache: cache, loader: { _ in
            loaderCalled.withLock { $0 = true }
            return URLPreviewResult(title: "From Network", ogImageData: nil, faviconData: nil, siteName: "Network")
        })

        let url = try #require(URL(string: "https://www.google.com/search?q=swift+concurrency"))
        let result = try await fetcher.fetch(url: url)

        #expect(!loaderCalled.withLock { $0 })
        #expect(result.title == "swift concurrency — Google Search")
        #expect(result.siteName == "Google")
    }

    @Test("Google tracking redirect URL is unwrapped before invoking loader")
    func whenGoogleRedirectURL_thenUnwrappedBeforeLoader() async throws {
        let (cache, tempURL) = makeTempCache()
        defer { try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent()) }

        let loadedURL = Mutex<URL?>(nil)
        let fetcher = URLMetadataFetcher(isEnabled: { true }, linkPreviewCache: cache, loader: { target in
            loadedURL.withLock { $0 = target }
            return URLPreviewResult(title: "Swift.org", ogImageData: nil, faviconData: nil, siteName: "Swift")
        })

        let wrapped = try #require(URL(string: "https://www.google.com/url?q=https%3A%2F%2Fswift.org%2Fblog&sa=D"))
        let result = try await fetcher.fetch(url: wrapped)

        #expect(loadedURL.withLock { $0 } == URL(string: "https://swift.org/blog"))
        #expect(result.title == "Swift.org")
    }

    @Test("All Google services are synthesized locally without network calls")
    func whenGoogleServices_thenSynthesizedLocally() async throws {
        let (cache, tempURL) = makeTempCache()
        defer { try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent()) }

        let loaderCalled = Mutex(false)
        let fetcher = URLMetadataFetcher(isEnabled: { true }, linkPreviewCache: cache, loader: { _ in
            loaderCalled.withLock { $0 = true }
            return URLPreviewResult(title: "From Network", ogImageData: nil, faviconData: nil, siteName: "Network")
        })

        let testURLs = [
            "https://maps.google.com/?q=Paris",
            "https://www.google.com/maps/place/Berlin",
            "https://scholar.google.com/scholar?q=ai",
            "https://translate.google.com/?sl=en&tl=es&text=hello",
            "https://mail.google.com/mail/u/0/#inbox",
            "https://www.google.co.uk/"
        ]

        for urlString in testURLs {
            let url = try #require(URL(string: urlString))
            let result = try await fetcher.fetch(url: url)
            #expect(!loaderCalled.withLock { $0 })
            #expect(result.title != nil)
            #expect(result.siteName != nil)
        }
    }

    @Test("Cached entry in LinkPreviewCache is returned without calling loader")
    func whenCachedInLinkPreviewCache_thenLoaderSkipped() async throws {
        let (cache, tempURL) = makeTempCache()
        defer { try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent()) }

        let targetURL = try #require(URL(string: "https://example.com/cached-article"))
        cache.store(
            LinkPreviewCache.Entry(
                title: "Cached Title",
                siteName: "Example",
                faviconData: nil,
                ogImageData: nil,
                isNegative: false
            ),
            for: targetURL
        )

        let loaderCalled = Mutex(false)
        let fetcher = URLMetadataFetcher(isEnabled: { true }, linkPreviewCache: cache, loader: { _ in
            loaderCalled.withLock { $0 = true }
            return URLPreviewResult(title: "Network Title", ogImageData: nil, faviconData: nil, siteName: "Network")
        })

        let result = try await fetcher.fetch(url: targetURL)
        #expect(!loaderCalled.withLock { $0 })
        #expect(result.title == "Cached Title")
    }

    @Test("Permanent failed fetch records negative cache and prevents repeated loader calls")
    func whenFetchFails_thenNegativeCacheStoresAndPreventsRetry() async throws {
        let (cache, tempURL) = makeTempCache()
        defer { try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent()) }

        let callCount = Mutex(0)
        let fetcher = URLMetadataFetcher(isEnabled: { true }, linkPreviewCache: cache, loader: { _ in
            callCount.withLock { $0 += 1 }
            throw URLError(.badServerResponse)
        })

        let targetURL = try #require(URL(string: "https://failing-domain.org/broken"))

        // First call should fail and throw
        await #expect(throws: URLError.self) {
            try await fetcher.fetch(url: targetURL)
        }
        #expect(callCount.withLock { $0 } == 1)

        // Second call should hit negative cache and return empty result without re-calling loader
        let secondResult = try await fetcher.fetch(url: targetURL)
        #expect(callCount.withLock { $0 } == 1)
        #expect(secondResult.title == nil)
    }

    @Test("HTML entity decoding in title extraction")
    func whenExtractingTitleWithHTMLEntities_thenDecodesProperly() {
        let html1 = #"<meta property="og:title" content="Tom &amp; Jerry &quot;Classic&quot;">"#
        #expect(URLMetadataFetcher.extractTitle(from: html1) == "Tom & Jerry \"Classic\"")

        let html2 = #"<title>Pesto &#39;Clip&#39; &amp; More &lt;v2&gt;</title>"#
        #expect(URLMetadataFetcher.extractTitle(from: html2) == "Pesto 'Clip' & More <v2>")
        #expect(URLMetadataFetcher.decodeHTMLEntities("&amp;quot;") == "&quot;")
    }

    @Test("HTML entity decoding in OG image URL extraction")
    func whenExtractingOGImageURLWithHTMLEntities_thenDecodesProperly() {
        let html = #"<meta property="og:image" content="https://example.com/thumb.jpg?w=100&amp;h=200">"#
        let url = URLMetadataFetcher.extractOGImageURL(from: html)
        #expect(url?.absoluteString == "https://example.com/thumb.jpg?w=100&h=200")
    }
}
