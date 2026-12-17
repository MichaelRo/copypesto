// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO
import PestoCore
import UniformTypeIdentifiers

public struct URLPreviewResult: Sendable {
    public let title: String?
    public let ogImageData: Data?
    public let faviconData: Data?
    public let siteName: String?

    public init(title: String?, ogImageData: Data?, faviconData: Data?, siteName: String?) {
        self.title = title
        self.ogImageData = ogImageData
        self.faviconData = faviconData
        self.siteName = siteName
    }
}

@MainActor
public final class URLMetadataFetcher {
    public static let shared: URLMetadataFetcher = {
        #if os(macOS)
        guard let millis = RuntimeConfiguration.current.linkPreviewStubMillis,
              RuntimeConfiguration.current.mode == .uiTest else { return URLMetadataFetcher() }
        return URLMetadataFetcher(loader: { try await LinkPreviewStub.load($0, delayMillis: millis) })
        #else
        return URLMetadataFetcher()
        #endif
    }()

    /// Upper bound for animated GIFs stored on the model. Larger payloads fall
    /// back to a static JPEG thumbnail to keep memory + SwiftData blobs sane.
    public nonisolated static let maxAnimatedGIFBytes = 8 * 1024 * 1024
    /// At most this many pages are fetched at once, and this many results are kept: flicking past hundreds of link
    /// cards
    /// must not contact every host together, and a session must not hold every picture it ever saw.
    public nonisolated static let maxConcurrentFetches = 3
    public nonisolated static let maxCachedPreviews = 100

    public nonisolated static let defaultUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) " +
        "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private var cache: [URL: URLPreviewResult] = [:]
    private var cacheOrder: [URL] = []
    private var inFlight: [URL: Task<URLPreviewResult, any Error>] = [:]
    private var remoteInFlight: [URL: RemotePictureRequest] = [:]
    private var remoteOutcomes: [URL: (data: Data?, until: ContinuousClock.Instant)] = [:]
    private var remoteExpiryTask: Task<Void, Never>?
    private var lastHostFetchTime: [String: ContinuousClock.Instant] = [:]
    private var running = 0
    private var waiting: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []
    private let isEnabled: @MainActor () -> Bool
    private let linkPreviewCache: LinkPreviewCache?
    private let session: URLSession
    private let hostInterval: Duration
    /// How a request waits for its host's turn: a sleep, except in a test that has to decide when the turn comes.
    private let waitForHost: @Sendable (Duration) async throws -> Void
    private let loader: (@Sendable (URL) async throws -> URLPreviewResult)?

    public init(
        isEnabled: @escaping @MainActor () -> Bool = { LinkPreviewPolicy.isEnabled() },
        linkPreviewCache: LinkPreviewCache? = LinkPreviewCache.shared,
        session: URLSession = .shared,
        hostInterval: Duration = .seconds(1),
        waitForHost: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        loader: (@Sendable (URL) async throws -> URLPreviewResult)? = nil
    ) {
        self.isEnabled = isEnabled
        self.linkPreviewCache = linkPreviewCache
        self.session = session
        self.hostInterval = hostInterval
        self.waitForHost = waitForHost
        self.loader = loader
    }

    public func fetch(url: URL, mayContinue: @escaping @MainActor @Sendable () -> Bool = { true }) async throws
        -> URLPreviewResult
    {
        // This is the one place that goes to the network, so it checks the person's switch itself.
        guard isEnabled() else { throw URLError(.dataNotAllowed) }
        guard mayContinue(), !Task.isCancelled else { throw CancellationError() }
        guard let unwrapped = LinkPreviewEligibility.fetchTarget(for: url) else { throw URLError(.unsupportedURL) }

        if let synth = SearchEnginePreviewSynthesizer.synthesize(unwrapped) {
            let result = URLPreviewResult(
                title: synth.title,
                ogImageData: nil,
                faviconData: nil,
                siteName: synth.siteName
            )
            remember(result, for: url)
            if unwrapped != url { remember(result, for: unwrapped) }
            return result
        }

        if let cached = cachedPreview(for: url, unwrapped: unwrapped) { return cached }

        // The same link asked for twice at once (a card scrolled off and back) is one request.
        if let pending = inFlight[url] ?? inFlight[unwrapped] {
            let result = try await pending.value
            guard mayContinue(), !Task.isCancelled else { throw CancellationError() }
            return result
        }
        let task = Task { try await fetchLimited(url: unwrapped, originalURL: url, mayContinue: mayContinue) }
        inFlight[url] = task
        if unwrapped != url { inFlight[unwrapped] = task }
        defer {
            inFlight[url] = nil
            if unwrapped != url { inFlight[unwrapped] = nil }
        }
        let result = try await task.value
        guard mayContinue(), !Task.isCancelled else { throw CancellationError() }
        return result
    }

    private func cachedPreview(for url: URL, unwrapped: URL) -> URLPreviewResult? {
        if let cached = cache[url] ?? cache[unwrapped] { return cached }
        guard let entry = linkPreviewCache?.entry(for: unwrapped) else { return nil }
        if entry.isNegative {
            let empty = URLPreviewResult(title: nil, ogImageData: nil, faviconData: nil, siteName: nil)
            remember(empty, for: url)
            return empty
        }
        let result = URLPreviewResult(
            title: entry.title, ogImageData: entry.ogImageData, faviconData: entry.faviconData, siteName: entry.siteName
        )
        remember(result, for: url)
        if unwrapped != url { remember(result, for: unwrapped) }
        return result
    }

    private func fetchDirectGIFOrPage(at url: URL, authorize: @Sendable (URL) async -> Bool) async throws
    -> URLPreviewResult {
        guard let data = await Self.downloadPicture(
            from: url, accept: "image/gif,image/webp,image/*;q=0.8,text/html;q=0.7", session: session
        ) else { throw URLError(.cannotDecodeContentData) }
        if let gif = Self.animatedGIFData(from: data), let card = Self.processOGImageData(gif) {
            return URLPreviewResult(
                title: url.lastPathComponent,
                ogImageData: card,
                faviconData: nil,
                siteName: url.host
            )
        }
        guard let html = String(bytes: data.prefix(64 * 1024), encoding: .utf8),
              html.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") else
        {
            throw URLError(.cannotDecodeContentData)
        }
        let page = await Self.scrapePageHead(html, pageURL: url, session: session, authorize: authorize)
        guard page.title != nil || page.ogImageData != nil else { throw URLError(.cannotDecodeContentData) }
        return URLPreviewResult(title: page.title, ogImageData: page.ogImageData, faviconData: nil, siteName: url.host)
    }

    private func throttleHostIfNeeded(_ host: String) async throws {
        guard !host.isEmpty, RuntimeConfiguration.current.linkPreviewStubMillis == nil else { return }
        let now = ContinuousClock.now
        if let nextAllowed = lastHostFetchTime[host], nextAllowed > now {
            let sleepTime = now.duration(to: nextAllowed)
            lastHostFetchTime[host] = nextAllowed + hostInterval
            try await waitForHost(sleepTime)
        } else {
            lastHostFetchTime[host] = now + hostInterval
        }
        if lastHostFetchTime.count > 100 {
            let current = ContinuousClock.now
            lastHostFetchTime = lastHostFetchTime.filter { $0.value > current }
        }
    }

    private func cachePreview(_ result: URLPreviewResult, originalURL: URL, unwrapped: URL, isNegative: Bool) {
        remember(result, for: originalURL)
        if unwrapped != originalURL { remember(result, for: unwrapped) }
        let entry = LinkPreviewCache.Entry(
            title: result.title,
            siteName: result.siteName,
            faviconData: result.faviconData,
            ogImageData: result.ogImageData,
            isNegative: isNegative
        )
        linkPreviewCache?.store(entry, for: unwrapped)
        if unwrapped != originalURL { linkPreviewCache?.store(entry, for: originalURL) }
    }

    private func fetchLimited(
        url: URL, originalURL: URL, mayContinue: @escaping @MainActor @Sendable () -> Bool
    ) async throws
    -> URLPreviewResult {
        guard await acquireSlot() else { throw CancellationError() }
        defer { releaseSlot() }

        try await throttleHostIfNeeded(url.host?.lowercased() ?? "")

        guard isEnabled(), mayContinue(), !Task.isCancelled else { throw CancellationError() }
        let authorize: @Sendable (URL) async -> Bool = {
            await self.authorizeSecondaryRequest($0, mayContinue: mayContinue)
        }

        do {
            let result: URLPreviewResult = if loader == nil, session === URLSession.shared,
                                              let backend = MediaFetching.current
            {
                try await backend.fetchLinkPreview(url: url)
            } else if Self.isDirectGIFLink(url) {
                try await fetchDirectGIFOrPage(at: url, authorize: authorize)
            } else if let loader {
                try await addingPageGIF(to: loader(url), for: url, authorize: authorize)
            } else {
                try await Self.loadFromNetwork(url: url, authorize: authorize)
            }
            guard isEnabled(), mayContinue(), !Task.isCancelled else { throw CancellationError() }
            cachePreview(result, originalURL: originalURL, unwrapped: url, isNegative: false)
            return result
        } catch {
            guard isEnabled(), mayContinue(), !Task.isCancelled else { throw CancellationError() }
            let negative = URLPreviewResult(title: nil, ogImageData: nil, faviconData: nil, siteName: nil)
            cachePreview(negative, originalURL: originalURL, unwrapped: url, isNegative: true)
            throw error
        }
    }

    private func remember(_ result: URLPreviewResult, for url: URL) {
        if cache[url] == nil { cacheOrder.append(url) }
        cache[url] = result
        while cacheOrder.count > Self.maxCachedPreviews {
            cache[cacheOrder.removeFirst()] = nil
        }
    }

    private func acquireSlot() async -> Bool {
        guard !Task.isCancelled else { return false }
        if running < Self.maxConcurrentFetches {
            running += 1
            return true
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { waiting.append((id, $0)) }
        } onCancel: {
            Task { @MainActor in
                guard let index = self.waiting.firstIndex(where: { $0.id == id }) else { return }
                self.waiting.remove(at: index).continuation.resume(returning: false)
            }
        }
    }

    private func releaseSlot() {
        if waiting.isEmpty {
            running -= 1
        } else {
            waiting.removeFirst().continuation.resume(returning: true)
        }
    }

    /// A page named for a GIF (a Tenor or Giphy link) has one as its picture, which LinkPresentation hands over as a
    /// still. Only such a page is read once more, for the address of that picture; any other link costs nothing extra.
    private func addingPageGIF(
        to result: URLPreviewResult, for url: URL, authorize: @Sendable (URL) async -> Bool
    ) async
    -> URLPreviewResult {
        guard result.ogImageData?.isGIF != true, Self.pageNamesAGIF(url) else { return result }
        let scraped = await Self.scrapePageHead(from: url, session: session, authorize: authorize)
        guard let gif = scraped.ogImageData, gif.isGIF else { return result }
        return URLPreviewResult(
            title: result.title ?? scraped.title, ogImageData: gif, faviconData: result.faviconData,
            siteName: result.siteName
        )
    }

    public nonisolated static func pageNamesAGIF(_ url: URL) -> Bool {
        url.path.lowercased().contains("gif")
    }

    public nonisolated static let maxDownloadBytes = 16 * 1024 * 1024

    public nonisolated static func isDirectGIFLink(_ url: URL) -> Bool {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return false }
        let path = url.path.lowercased()
        return url.pathExtension.lowercased() == "gif" || path.hasSuffix(".gif") || path.contains(".gif/")
    }

    /// The GIF at `url` (transcoding animated WebP/APNG when needed), or nil for an error status, non-animated body,
    /// or one over `maxDownloadBytes`.
    public nonisolated static func downloadGIF(from url: URL, session: URLSession = .shared) async -> Data? {
        guard let data = await downloadPicture(
            from: url, accept: "image/gif,image/webp,image/*;q=0.8", session: session
        ) else {
            return nil
        }
        return animatedGIFData(from: data)
    }

    private nonisolated static func animatedGIFData(from data: Data) -> Data? {
        if data.isGIF { return data }
        return ImageDownsampler.animatedGIF(from: data, maxPixel: 480, maxFrames: 60)
    }

    /// What is at `url` as a picture request gets it (a GIF, an animated WebP), or nil for an error status or a body
    /// over `maxDownloadBytes`. The caller decides whether it is the animation it wanted.
    public nonisolated static func ephemeralConfiguration(
        from base: URLSessionConfiguration = .ephemeral
    )
    -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.protocolClasses = base.protocolClasses
        return configuration
    }

    public nonisolated static func downloadPicture(
        from url: URL, accept: String = "image/gif,image/webp,image/*;q=0.8", session: URLSession = .shared
    ) async
    -> Data? {
        if session === URLSession.shared, let backend = MediaFetching.current {
            return await backend.downloadPicture(from: url, accept: accept)
        }
        return await downloadPictureDirectly(from: url, accept: accept, session: session)
    }

    public nonisolated static func downloadPictureDirectly(
        from url: URL, accept: String = "image/gif,image/webp,image/*;q=0.8", session: URLSession = .shared
    ) async
    -> Data? {
        guard LinkPreviewEligibility.isEligible(url),
              LinkPreviewEligibility.hasOnlyPublicResolvedAddresses(url.host ?? "") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(defaultUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        let download = BoundedDownload(limit: maxDownloadBytes)
        let configuration = ephemeralConfiguration(from: session.configuration)
        configuration.timeoutIntervalForResource = 15
        let owned = URLSession(configuration: configuration, delegate: download, delegateQueue: nil)
        defer { owned.finishTasksAndInvalidate() }
        return await download.run(owned.dataTask(with: request))
    }

    public nonisolated static func fetchPreviewDirectly(url: URL) async throws -> URLPreviewResult {
        guard LinkPreviewEligibility.isEligible(url),
              LinkPreviewEligibility.hasOnlyPublicResolvedAddresses(url.host ?? "") else
        {
            throw URLError(.badURL)
        }
        let authorize: @Sendable (URL) async -> Bool = { _ in !Task.isCancelled }
        if isDirectGIFLink(url) {
            guard let data = await downloadPictureDirectly(
                from: url, accept: "image/gif,image/webp,image/*;q=0.8,text/html;q=0.7"
            ) else { throw URLError(.cannotDecodeContentData) }
            if let gif = animatedGIFData(from: data), let card = processOGImageData(gif) {
                return URLPreviewResult(
                    title: url.lastPathComponent, ogImageData: card, faviconData: nil, siteName: url.host
                )
            }
            guard let html = String(bytes: data.prefix(64 * 1024), encoding: .utf8),
                  html.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") else
            {
                throw URLError(.cannotDecodeContentData)
            }
            let session = URLSession(configuration: ephemeralConfiguration())
            defer { session.finishTasksAndInvalidate() }
            let page = await scrapePageHead(html, pageURL: url, session: session, authorize: authorize)
            guard page.title != nil || page.ogImageData != nil else { throw URLError(.cannotDecodeContentData) }
            return URLPreviewResult(
                title: page.title,
                ogImageData: page.ogImageData,
                faviconData: nil,
                siteName: url.host
            )
        }
        return try await loadFromNetwork(url: url, authorize: authorize)
    }

    private nonisolated static func loadFromNetwork(
        url: URL, authorize: @Sendable (URL) async -> Bool
    ) async throws
    -> URLPreviewResult {
        guard LinkPreviewEligibility.isEligible(url),
              LinkPreviewEligibility.hasOnlyPublicResolvedAddresses(url.host ?? "") else
        {
            throw URLError(.badURL)
        }
        let session = URLSession(configuration: ephemeralConfiguration())
        defer { session.finishTasksAndInvalidate() }
        let scraped = await scrapePageHead(from: url, session: session, authorize: authorize)
        guard scraped.title != nil || scraped.ogImageData != nil else {
            throw URLError(.badServerResponse)
        }
        return URLPreviewResult(
            title: scraped.title,
            ogImageData: scraped.ogImageData,
            faviconData: nil,
            siteName: url.host
        )
    }
}

extension URLMetadataFetcher {
    nonisolated static func scrapePageHead(
        from url: URL,
        session: URLSession = .shared
    ) async
    -> ScrapedPageHead {
        await scrapePageHead(from: url, session: session, authorize: { _ in !Task.isCancelled })
    }

    private nonisolated static func scrapePageHead(
        from url: URL, session: URLSession, authorize: @Sendable (URL) async -> Bool
    ) async
    -> ScrapedPageHead {
        guard await authorize(url) else { return ScrapedPageHead(title: nil, ogImageData: nil) }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue(defaultUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        // Limit HTML download to 256 KB so large pages with inline styles/JSON-LD before og:image still resolve
        let download = BoundedDownload(limit: 256 * 1024)
        let owned = URLSession(
            configuration: ephemeralConfiguration(from: session.configuration),
            delegate: download,
            delegateQueue: nil
        )
        defer { owned.finishTasksAndInvalidate() }
        guard let data = await download.run(owned.dataTask(with: request)),
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) else
        {
            return ScrapedPageHead(title: nil, ogImageData: nil)
        }

        return await scrapePageHead(html, pageURL: url, session: session, authorize: authorize)
    }

    private nonisolated static func scrapePageHead(
        _ html: String, pageURL: URL, session: URLSession, authorize: @Sendable (URL) async -> Bool
    ) async
    -> ScrapedPageHead {
        let title = extractTitle(from: html)
        guard let imageURL = extractOGImageURL(from: html, baseURL: pageURL), imageURL != pageURL else {
            return ScrapedPageHead(title: title, ogImageData: nil)
        }

        // The address came out of a page we do not control: it is vetted like the page's own (R-03, S-19).
        guard LinkPreviewEligibility.isEligible(imageURL),
              LinkPreviewEligibility.hasOnlyPublicResolvedAddresses(imageURL.host ?? ""),
              await authorize(imageURL) else
        {
            return ScrapedPageHead(title: title, ogImageData: nil)
        }
        var imgRequest = URLRequest(url: imageURL, timeoutInterval: 10)
        imgRequest.setValue(defaultUserAgent, forHTTPHeaderField: "User-Agent")
        imgRequest.setValue("image/*;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        let imgDownload = BoundedDownload(limit: maxDownloadBytes)
        let imgOwned = URLSession(
            configuration: ephemeralConfiguration(from: session.configuration),
            delegate: imgDownload,
            delegateQueue: nil
        )
        defer { imgOwned.finishTasksAndInvalidate() }
        guard let imgData = await imgDownload.run(imgOwned.dataTask(with: imgRequest)) else {
            return ScrapedPageHead(title: title, ogImageData: nil)
        }
        return ScrapedPageHead(title: title, ogImageData: processOGImageData(imgData))
    }

    /// Fetches the head of the page HTML at `url` and attempts to scrape the OpenGraph / Twitter preview image.
    nonisolated static func scrapeOGImage(from url: URL, session: URLSession = .shared) async -> Data? {
        await scrapePageHead(from: url, session: session).ogImageData
    }
}

extension URLMetadataFetcher {
    private func authorizeSecondaryRequest(_ url: URL, mayContinue: @MainActor () -> Bool) async -> Bool {
        guard isEnabled(), mayContinue(), !Task.isCancelled else { return false }
        do { try await throttleHostIfNeeded(url.host?.lowercased() ?? "") } catch { return false }
        return isEnabled() && mayContinue() && !Task.isCancelled
    }

    private struct RemotePictureRequest {
        let id: UUID
        let task: Task<Void, Never>
        var waiters: [UUID: CheckedContinuation<Data?, Never>]
    }

    func fetchRemotePicture(
        from address: URL, mayFetch: @escaping @Sendable () async -> Bool,
        download: @escaping @Sendable (URL) async -> Data?
    ) async
    -> Data? {
        guard !Task.isCancelled, var parts = URLComponents(url: address, resolvingAgainstBaseURL: false) else {
            return nil
        }
        parts.scheme = parts.scheme?.lowercased()
        parts.host = parts.host?.lowercased()
        parts.fragment = nil
        guard let url = parts.url else { return nil }

        remoteOutcomes = remoteOutcomes.filter { $0.value.until > .now }
        if let recent = remoteOutcomes[url] { return recent.data }

        let waiter = UUID()
        let result: Data? = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if remoteInFlight[url] != nil {
                    remoteInFlight[url]?.waiters[waiter] = continuation
                    return
                }
                guard remoteInFlight.count < 12 else {
                    continuation.resume(returning: nil)
                    return
                }
                let task = Task {
                    let data = await fetchRemotePictureLimited(from: url, mayFetch: mayFetch, download: download)
                    guard remoteInFlight[url]?.id == waiter,
                          let request = remoteInFlight.removeValue(forKey: url) else { return }
                    for listener in request.waiters.values {
                        listener.resume(returning: data)
                    }
                }
                remoteInFlight[url] = RemotePictureRequest(id: waiter, task: task, waiters: [waiter: continuation])
            }
        } onCancel: {
            Task { @MainActor in self.cancelRemoteWaiter(waiter, for: url) }
        }
        guard await mayFetch(), !Task.isCancelled else { return nil }
        return result
    }

    private func cancelRemoteWaiter(_ id: UUID, for url: URL) {
        guard let listener = remoteInFlight[url]?.waiters.removeValue(forKey: id) else { return }
        if remoteInFlight[url]?.waiters.isEmpty == true {
            remoteInFlight.removeValue(forKey: url)?.task.cancel()
        }
        listener.resume(returning: nil)
    }

    private func fetchRemotePictureLimited(
        from url: URL, mayFetch: @Sendable () async -> Bool, download: @Sendable (URL) async -> Data?
    ) async
    -> Data? {
        guard await acquireSlot() else { return nil }
        defer { releaseSlot() }
        guard await mayFetch(), !Task.isCancelled else { return nil }
        do { try await throttleHostIfNeeded(url.host ?? "") } catch { return nil }
        guard await mayFetch(), !Task.isCancelled else { return nil }
        let data = await download(url)
        guard await mayFetch(), !Task.isCancelled else { return nil }
        // Keep only recent outcomes in memory. The history still owns the saved image bytes.
        remoteOutcomes[url] = (data, .now + .seconds(30))
        while remoteOutcomes.count > 12
            || remoteOutcomes.values.reduce(0, { $0 + ($1.data?.count ?? 0) }) > Self.maxDownloadBytes
        {
            guard let oldest = remoteOutcomes.min(by: { $0.value.until < $1.value.until })?.key else { break }
            remoteOutcomes[oldest] = nil
        }
        scheduleRemoteOutcomeExpiry()
        return data
    }

    private func scheduleRemoteOutcomeExpiry() {
        remoteExpiryTask?.cancel()
        guard let next = remoteOutcomes.values.map(\.until).min() else { return }
        remoteExpiryTask = Task { [weak self] in
            do { try await Task.sleep(until: next, clock: .continuous) } catch { return }
            guard let self else { return }
            remoteOutcomes = remoteOutcomes.filter { $0.value.until > .now }
            scheduleRemoteOutcomeExpiry()
        }
    }
}
