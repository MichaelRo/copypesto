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
    public enum FetchError: Error, Equatable, Sendable {
        case transient(URLError.Code)
        case rateLimited(statusCode: Int, retryAfter: TimeInterval?)
        case blocked
        case tooLarge
        case noMetadata
        case permanentHTTP(Int)

        public var isTransient: Bool {
            switch self {
            case .transient, .rateLimited: true
            case .blocked, .tooLarge, .noMetadata, .permanentHTTP: false
            }
        }
    }

    public static let shared: URLMetadataFetcher = {
        #if os(macOS) && (DEBUG || PESTO_TEST_HOOKS)
        guard let millis = RuntimeConfiguration.current.linkPreviewStubMillis,
              RuntimeConfiguration.current.mode == .uiTest else { return URLMetadataFetcher() }
        return URLMetadataFetcher(loader: { try await LinkPreviewStub.load($0, delayMillis: millis) })
        #else
        return URLMetadataFetcher()
        #endif
    }()

    // Upper bound for animated GIFs stored as link previews. Larger payloads step down dimensions/frames first and
    // fall back to a static JPEG thumbnail only if the smallest tier still exceeds this cap. Kept tighter on iOS
    // where decoding runs in-process under tighter jetsam memory budgets.
    #if os(macOS)
    public nonisolated static let maxAnimatedGIFBytes = 24 * 1024 * 1024
    #else
    public nonisolated static let maxAnimatedGIFBytes = 8 * 1024 * 1024
    #endif
    /// At most this many pages are fetched at once, and this many results / bytes are kept in memory.
    public nonisolated static let maxConcurrentFetches = 3
    public nonisolated static let maxCachedPreviews = 100
    public nonisolated static let maxCachedBytes = 10 * 1024 * 1024
    nonisolated static let maxSingleMemoryCacheBytes = 4 * 1024 * 1024
    #if os(macOS)
    public nonisolated static let maxDownloadBytes = 32 * 1024 * 1024
    #else
    public nonisolated static let maxDownloadBytes = 16 * 1024 * 1024
    #endif
    /// Memory budget for recent remote picture outcomes, decoupled from `maxDownloadBytes` so large downloads do not
    /// bloat resident memory.
    nonisolated static let maxRemoteOutcomeCacheBytes = 16 * 1024 * 1024

    public nonisolated static let defaultUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) " +
        "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    /// Generic non-identifying non-browser User-Agent used only for hosts (such as `open.spotify.com`) whose desktop
    /// browser response is an empty SPA shell without OpenGraph tags, while their standard SSR response includes
    /// `og:title`, `og:description`, and `og:image` on the exact same origin URL (ADR 0005).
    nonisolated static let ssrCompatibleUserAgent = "Mozilla/5.0 (compatible)"

    nonisolated static func userAgent(for url: URL) -> String {
        if isSpotifyContentURL(url) {
            return ssrCompatibleUserAgent
        }
        return defaultUserAgent
    }

    nonisolated static func isSpotifyContentURL(_ url: URL) -> Bool {
        guard url.host?.lowercased() == "open.spotify.com" else { return false }
        let parts = url.path.split(separator: "/").map { $0.lowercased() }
        guard let first = parts.first else { return false }
        let kind: String = if first.hasPrefix("intl-"), parts.count >= 2 {
            parts[1]
        } else {
            first
        }
        return ["track", "album", "artist", "playlist", "episode", "show"].contains(kind)
    }

    struct PreviewRequest {
        let id: UUID
        let task: Task<Void, Never>
        var waiters: [UUID: CheckedContinuation<Result<URLPreviewResult, any Error>, Never>]
    }

    struct RemotePictureRequest {
        let id: UUID
        let task: Task<Void, Never>
        var waiters: [UUID: CheckedContinuation<RemoteGIFOutcome, Never>]
    }

    struct HostCooldown {
        var until: ContinuousClock.Instant
        var strikes: Int
    }

    var cache: [URL: URLPreviewResult] = [:]
    var cacheOrder: [URL] = []
    var cachedBytes = 0
    var inFlight: [URL: PreviewRequest] = [:]
    var remoteInFlight: [URL: RemotePictureRequest] = [:]
    var remoteOutcomes: [URL: (outcome: RemoteGIFOutcome, until: ContinuousClock.Instant)] = [:]
    var remoteExpiryTask: Task<Void, Never>?
    var lastHostFetchTime: [String: ContinuousClock.Instant] = [:]
    var hostCooldowns: [String: HostCooldown] = [:]
    var running = 0
    var waiting: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []
    /// Set once in `init` and cancelled only in nonisolated `deinit` (macOS 15 / iOS 18 deployment target).
    private nonisolated(unsafe) var memoryPressureSource: (any DispatchSourceMemoryPressure)?
    let isEnabled: @MainActor () -> Bool
    let linkPreviewCache: LinkPreviewCache?
    let session: URLSession
    let hostInterval: Duration
    /// How a request waits for its host's turn: a sleep, except in a test that has to decide when the turn comes.
    let waitForHost: @Sendable (Duration) async throws -> Void
    let loader: (@Sendable (URL) async throws -> URLPreviewResult)?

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
        installMemoryPressureObserver()
    }

    deinit {
        memoryPressureSource?.cancel()
    }

    public var inMemoryCachedBytes: Int {
        cachedBytes
    }

    public func purgeMemoryCache() {
        cache.removeAll()
        cacheOrder.removeAll()
        cachedBytes = 0
        remoteOutcomes.removeAll()
        remoteExpiryTask?.cancel()
        remoteExpiryTask = nil
        let dropped = Array(remoteInFlight.values)
        remoteInFlight.removeAll()
        for request in dropped {
            request.task.cancel()
            for waiter in request.waiters.values {
                waiter.resume(returning: .failed)
            }
        }
        lastHostFetchTime.removeAll()
    }

    private func installMemoryPressureObserver() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.purgeMemoryCache()
            }
        }
        source.resume()
        memoryPressureSource = source
    }

    public func fetch(url: URL, mayContinue: @escaping @MainActor @Sendable () -> Bool = { true }) async throws
        -> URLPreviewResult
    {
        // This is the one place that goes to the network, so it checks the person's switch itself.
        guard isEnabled() else { throw URLError(.dataNotAllowed) }
        guard mayContinue(), !Task.isCancelled else { throw CancellationError() }
        guard let unwrapped = LinkPreviewEligibility.fetchTarget(for: url) else { throw URLError(.unsupportedURL) }
        let canonical = URLCanonicalizer.canonicalize(unwrapped)

        if let synth = SearchEnginePreviewSynthesizer.synthesize(unwrapped)
            ?? SearchEnginePreviewSynthesizer.synthesize(canonical)
        {
            let result = URLPreviewResult(
                title: synth.title, ogImageData: nil, faviconData: nil, siteName: synth.siteName
            )
            remember(result, for: canonical)
            return result
        }

        if SearchEngineHosts.forbidsAutomatedNetworkFetch(canonical) {
            let local = URLPreviewResult(title: nil, ogImageData: nil, faviconData: nil, siteName: canonical.host)
            remember(local, for: canonical)
            return local
        }

        if let cached = cachedPreview(for: canonical) { return cached }

        if let host = canonical.host?.lowercased(), isHostInCooldown(host) {
            throw FetchError.rateLimited(statusCode: 429, retryAfter: nil)
        }

        let waiter = UUID()
        let outcome: Result<URLPreviewResult, any Error> = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if inFlight[canonical] != nil {
                    inFlight[canonical]?.waiters[waiter] = continuation
                    return
                }
                let task = Task {
                    let result: Result<URLPreviewResult, any Error>
                    do {
                        result = try await .success(fetchLimited(url: canonical, mayContinue: mayContinue))
                    } catch {
                        result = .failure(error)
                    }
                    guard inFlight[canonical]?.id == waiter,
                          let request = inFlight.removeValue(forKey: canonical) else { return }
                    for listener in request.waiters.values {
                        listener.resume(returning: result)
                    }
                }
                inFlight[canonical] = PreviewRequest(id: waiter, task: task, waiters: [waiter: continuation])
            }
        } onCancel: {
            Task { @MainActor in self.cancelPreviewWaiter(waiter, for: canonical) }
        }
        guard mayContinue(), !Task.isCancelled else { throw CancellationError() }
        return try outcome.get()
    }

    private func cancelPreviewWaiter(_ id: UUID, for url: URL) {
        guard let listener = inFlight[url]?.waiters.removeValue(forKey: id) else { return }
        if inFlight[url]?.waiters.isEmpty == true {
            inFlight.removeValue(forKey: url)?.task.cancel()
        }
        listener.resume(returning: .failure(CancellationError()))
    }

    private func fetchLimited(
        url: URL, mayContinue: @escaping @MainActor @Sendable () -> Bool
    ) async throws
    -> URLPreviewResult {
        guard await acquireSlot() else { throw CancellationError() }
        defer { releaseSlot() }

        let host = url.host?.lowercased() ?? ""
        if isHostInCooldown(host) {
            throw FetchError.rateLimited(statusCode: 429, retryAfter: nil)
        }

        try await throttleHostIfNeeded(host)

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
                try await Self.fetchDirectGIFOrPageOffMain(at: url, session: session, authorize: authorize)
            } else if let loader {
                try await addingPageGIF(to: loader(url), for: url, authorize: authorize)
            } else {
                try await Self.loadFromNetwork(
                    url: url, session: session, authorize: authorize, authorizePrimary: false
                )
            }
            guard isEnabled(), mayContinue(), !Task.isCancelled else { throw CancellationError() }
            clearHostCooldown(for: host)
            cachePreview(result, canonical: url, isNegative: false)
            return result
        } catch {
            guard isEnabled(), mayContinue(), !Task.isCancelled else { throw CancellationError() }
            recordHostCooldown(for: host, error: error)
            if !Self.isTransientError(error) {
                let negative = URLPreviewResult(title: nil, ogImageData: nil, faviconData: nil, siteName: nil)
                cachePreview(negative, canonical: url, isNegative: true)
            }
            throw error
        }
    }

    public nonisolated static func isTransientError(_ error: any Error) -> Bool {
        if error is CancellationError { return true }
        if let fetchError = error as? FetchError { return fetchError.isTransient }
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .cancelled, .timedOut, .networkConnectionLost, .notConnectedToInternet,
             .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
            return true
        default:
            return false
        }
    }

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

    public nonisolated static func isDirectGIFLink(_ url: URL) -> Bool {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return false }
        let path = url.path.lowercased()
        return url.pathExtension.lowercased() == "gif" || path.hasSuffix(".gif") || path.contains(".gif/")
    }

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

    public nonisolated static func fetchPreviewDirectly(
        url: URL,
        authorize: (@Sendable (URL) async -> Bool)? = nil
    ) async throws
    -> URLPreviewResult {
        guard LinkPreviewEligibility.isEligible(url),
              !SearchEngineHosts.forbidsAutomatedNetworkFetch(url),
              await LinkPreviewEligibility.hasOnlyPublicResolvedAddressesAsync(url.host ?? "") else
        {
            throw FetchError.blocked
        }
        let check = authorize ?? { _ in !Task.isCancelled }
        if isDirectGIFLink(url) {
            return try await fetchDirectGIFOrPageOffMain(at: url, session: .shared, authorize: check)
        }
        return try await loadFromNetwork(
            url: url, session: .shared, authorize: check, authorizePrimary: true, verifiedPublicHost: true
        )
    }

    private nonisolated static func fetchDirectGIFOrPageOffMain(
        at url: URL, session: URLSession, authorize: @Sendable (URL) async -> Bool
    ) async throws
    -> URLPreviewResult {
        guard LinkPreviewEligibility.isEligible(url),
              !SearchEngineHosts.forbidsAutomatedNetworkFetch(url),
              await LinkPreviewEligibility.hasOnlyPublicResolvedAddressesAsync(url.host ?? "") else
        {
            throw FetchError.blocked
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(defaultUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("image/gif,image/webp,image/*;q=0.8,text/html;q=0.7", forHTTPHeaderField: "Accept")
        let outcome = await BoundedDownload.run(
            request: request, limit: maxDownloadBytes, mode: .rejectOverLimit, timeoutForResource: 15, session: session
        )
        let data: Data
        let finalURL: URL?
        switch outcome {
        case let .success(received, resolved):
            data = received
            finalURL = resolved
        case let .failure(failure):
            throw mapDownloadFailure(failure)
        }
        if let card = await processOGImageData(data) {
            return URLPreviewResult(
                title: url.lastPathComponent, ogImageData: card, faviconData: nil, siteName: url.host
            )
        }
        let html = decodeLossyUTF8(data.prefix(64 * 1024))
        guard html.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") else {
            throw FetchError.noMetadata
        }
        let page = await scrapePageHead(html, pageURL: finalURL ?? url, session: session, authorize: authorize)
        guard page.title != nil || page.ogImageData != nil else { throw FetchError.noMetadata }
        return URLPreviewResult(
            title: page.title, ogImageData: page.ogImageData, faviconData: nil, siteName: page.siteName ?? url.host
        )
    }

    private nonisolated static func loadFromNetwork(
        url: URL,
        session: URLSession,
        authorize: @Sendable (URL) async -> Bool,
        authorizePrimary: Bool,
        verifiedPublicHost: Bool = false
    ) async throws
    -> URLPreviewResult {
        guard LinkPreviewEligibility.isEligible(url),
              !SearchEngineHosts.forbidsAutomatedNetworkFetch(url) else
        {
            throw FetchError.blocked
        }
        if !verifiedPublicHost {
            guard await LinkPreviewEligibility.hasOnlyPublicResolvedAddressesAsync(url.host ?? "") else {
                throw FetchError.blocked
            }
        }
        let scraped = try await scrapePageHeadThrowing(
            from: url, session: session, authorize: authorize, authorizePrimary: authorizePrimary
        )
        guard scraped.title != nil || scraped.ogImageData != nil else {
            throw FetchError.noMetadata
        }
        return URLPreviewResult(
            title: scraped.title,
            ogImageData: scraped.ogImageData,
            faviconData: nil,
            siteName: scraped.siteName ?? url.host
        )
    }

    /// Truncated HTML prefixes can split a multibyte UTF-8 sequence; lossy decoding keeps the valid head intact.
    nonisolated static func decodeLossyUTF8(_ data: Data) -> String {
        // swiftlint:disable:next optional_data_string_conversion
        String(decoding: data, as: UTF8.self)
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
        await (try? scrapePageHeadThrowing(from: url, session: session, authorize: authorize))
            ?? ScrapedPageHead(title: nil, ogImageData: nil)
    }

    private nonisolated static func scrapePageHeadThrowing(
        from url: URL, session: URLSession, authorize: @Sendable (URL) async -> Bool, authorizePrimary: Bool = true
    ) async throws
    -> ScrapedPageHead {
        guard !SearchEngineHosts.forbidsAutomatedNetworkFetch(url) else { throw FetchError.blocked }
        if authorizePrimary {
            guard await authorize(url) else { throw CancellationError() }
        }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue(userAgent(for: url), forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        let outcome = await BoundedDownload.run(
            request: request, limit: 256 * 1024, mode: .prefixUntilHeadEnd, timeoutForResource: 10, session: session
        )
        switch outcome {
        case let .success(data, finalURL):
            let html = decodeLossyUTF8(data)
            return await scrapePageHead(html, pageURL: finalURL ?? url, session: session, authorize: authorize)
        case let .failure(failure):
            throw mapDownloadFailure(failure)
        }
    }

    nonisolated static func mapDownloadFailure(_ failure: BoundedDownload.Failure) -> any Error {
        switch failure {
        case let .httpStatus(code, retryAfter) where code == 429 || code == 503:
            FetchError.rateLimited(statusCode: code, retryAfter: retryAfter)
        case let .httpStatus(code, _) where code == 403:
            FetchError.blocked
        case let .httpStatus(code, _):
            FetchError.permanentHTTP(code)
        case .blockedRedirect, .ssrfBlocked:
            FetchError.blocked
        case .exceededLimit:
            FetchError.tooLarge
        case .unsupportedContentType:
            FetchError.noMetadata
        case .cancelled:
            CancellationError()
        case let .transport(code):
            FetchError.transient(code)
        }
    }

    private nonisolated static func scrapePageHead(
        _ html: String, pageURL: URL, session: URLSession, authorize: @Sendable (URL) async -> Bool
    ) async
    -> ScrapedPageHead {
        let head = scanHeadMetadata(in: html)
        let rawTitle = extractTitle(from: head, pageURL: pageURL)
        let siteName = extractSiteName(from: head)
        let isSpotify = pageURL.host?.lowercased() == "open.spotify.com"
        let title: String? = if isSpotify, head.ogTitle == nil,
                                ClipboardItem.isPoisonedSpotifyShell(title: rawTitle, hasImage: false)
        {
            nil
        } else {
            rawTitle
        }
        guard let imageURL = extractOGImageURL(from: head, baseURL: pageURL), imageURL != pageURL else {
            return ScrapedPageHead(title: title, siteName: siteName, ogImageData: nil)
        }

        guard LinkPreviewEligibility.isEligible(imageURL),
              !SearchEngineHosts.forbidsAutomatedNetworkFetch(imageURL),
              await LinkPreviewEligibility.hasOnlyPublicResolvedAddressesAsync(imageURL.host ?? ""),
              await authorize(imageURL) else
        {
            return ScrapedPageHead(title: title, siteName: siteName, ogImageData: nil)
        }
        var imgRequest = URLRequest(url: imageURL, timeoutInterval: 10)
        imgRequest.setValue(defaultUserAgent, forHTTPHeaderField: "User-Agent")
        imgRequest.setValue("image/*;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        guard case let .success(imgData, _) = await BoundedDownload.run(
            request: imgRequest, limit: maxDownloadBytes, mode: .rejectOverLimit,
            timeoutForResource: 15, session: session
        ) else {
            return ScrapedPageHead(title: title, siteName: siteName, ogImageData: nil)
        }
        return await ScrapedPageHead(title: title, siteName: siteName, ogImageData: processOGImageData(imgData))
    }

    nonisolated static func scrapeOGImage(from url: URL, session: URLSession = .shared) async -> Data? {
        await scrapePageHead(from: url, session: session).ogImageData
    }
}

public extension URLMetadataFetcher {
    nonisolated static func downloadPictureOutcome(
        from url: URL, accept: String = "image/gif,image/webp,image/*;q=0.8", session: URLSession = .shared
    ) async
    -> Result<Data?, FetchError> {
        guard !SearchEngineHosts.forbidsAutomatedNetworkFetch(url) else { return .failure(.blocked) }
        if session === URLSession.shared, let backend = MediaFetching.current {
            return await backend.downloadPictureOutcome(from: url, accept: accept)
        }
        return await downloadPictureOutcomeDirectly(from: url, accept: accept, session: session)
    }

    nonisolated static func downloadPictureOutcomeDirectly(
        from url: URL, accept: String = "image/gif,image/webp,image/*;q=0.8", session: URLSession = .shared
    ) async
    -> Result<Data?, FetchError> {
        guard LinkPreviewEligibility.isEligible(url),
              !SearchEngineHosts.forbidsAutomatedNetworkFetch(url),
              await LinkPreviewEligibility.hasOnlyPublicResolvedAddressesAsync(url.host ?? "") else
        {
            return .failure(.blocked)
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(defaultUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        switch await BoundedDownload.run(
            request: request, limit: maxDownloadBytes, mode: .rejectOverLimit, timeoutForResource: 15, session: session
        ) {
        case let .success(data, _):
            return .success(data)
        case let .failure(failure):
            if let mapped = mapDownloadFailure(failure) as? FetchError {
                return .failure(mapped)
            }
            return .success(nil)
        }
    }
}
