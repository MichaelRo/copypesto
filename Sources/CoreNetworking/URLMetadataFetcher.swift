// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO
import LinkPresentation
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
    private let loader: (@Sendable (URL) async throws -> URLPreviewResult)?

    public init(
        isEnabled: @escaping @MainActor () -> Bool = { LinkPreviewPolicy.isEnabled() },
        linkPreviewCache: LinkPreviewCache? = LinkPreviewCache.shared,
        session: URLSession = .shared,
        hostInterval: Duration = .seconds(1),
        loader: (@Sendable (URL) async throws -> URLPreviewResult)? = nil
    ) {
        self.isEnabled = isEnabled
        self.linkPreviewCache = linkPreviewCache
        self.session = session
        self.hostInterval = hostInterval
        self.loader = loader
    }

    public func fetch(url: URL) async throws -> URLPreviewResult {
        // This is the one place that goes to the network, so it checks the person's switch itself.
        guard isEnabled() else { throw URLError(.dataNotAllowed) }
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

        if let cached = cache[url] ?? cache[unwrapped] { return cached }

        if let entry = linkPreviewCache?.entry(for: unwrapped) {
            if entry.isNegative {
                let empty = URLPreviewResult(title: nil, ogImageData: nil, faviconData: nil, siteName: nil)
                remember(empty, for: url)
                return empty
            }
            let result = URLPreviewResult(
                title: entry.title,
                ogImageData: entry.ogImageData,
                faviconData: entry.faviconData,
                siteName: entry.siteName
            )
            remember(result, for: url)
            if unwrapped != url { remember(result, for: unwrapped) }
            return result
        }

        // The same link asked for twice at once (a card scrolled off and back) is one request.
        if let pending = inFlight[url] ?? inFlight[unwrapped] { return try await pending.value }
        let task = Task { try await fetchLimited(url: unwrapped, originalURL: url) }
        inFlight[url] = task
        if unwrapped != url { inFlight[unwrapped] = task }
        defer {
            inFlight[url] = nil
            if unwrapped != url { inFlight[unwrapped] = nil }
        }
        return try await task.value
    }

    private func fetchDirectGIFOrPage(at url: URL) async throws -> URLPreviewResult {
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
        let page = await Self.scrapePageHead(
            html, pageURL: url, session: session, authorize: authorizeSecondaryRequest
        )
        guard page.title != nil || page.ogImageData != nil else { throw URLError(.cannotDecodeContentData) }
        return URLPreviewResult(title: page.title, ogImageData: page.ogImageData, faviconData: nil, siteName: url.host)
    }

    private func throttleHostIfNeeded(_ host: String) async throws {
        guard !host.isEmpty, RuntimeConfiguration.current.linkPreviewStubMillis == nil else { return }
        let now = ContinuousClock.now
        if let nextAllowed = lastHostFetchTime[host], nextAllowed > now {
            let sleepTime = now.duration(to: nextAllowed)
            lastHostFetchTime[host] = nextAllowed + hostInterval
            try await Task.sleep(for: sleepTime)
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

    private func fetchLimited(url: URL, originalURL: URL) async throws -> URLPreviewResult {
        guard await acquireSlot() else { throw CancellationError() }
        defer { releaseSlot() }

        try await throttleHostIfNeeded(url.host?.lowercased() ?? "")

        guard isEnabled() else { throw URLError(.dataNotAllowed) }

        do {
            let result = if Self.isDirectGIFLink(url) {
                try await fetchDirectGIFOrPage(at: url)
            } else if let loader {
                try await addingPageGIF(to: loader(url), for: url)
            } else {
                try await Self.loadFromNetwork(url: url, authorize: authorizeSecondaryRequest)
            }
            cachePreview(result, originalURL: originalURL, unwrapped: url, isNegative: false)
            return result
        } catch {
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
    private func addingPageGIF(to result: URLPreviewResult, for url: URL) async -> URLPreviewResult {
        guard result.ogImageData?.isGIF != true, Self.pageNamesAGIF(url) else { return result }
        let scraped = await Self.scrapePageHead(from: url, session: session, authorize: authorizeSecondaryRequest)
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
    public nonisolated static func downloadPicture(
        from url: URL, accept: String = "image/gif,image/webp,image/*;q=0.8", session: URLSession = .shared
    ) async
    -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(defaultUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        let download = BoundedDownload(limit: maxDownloadBytes)
        let configuration = session.configuration
        configuration.timeoutIntervalForResource = 15
        configuration.urlCache = nil
        let owned = URLSession(configuration: configuration, delegate: download, delegateQueue: nil)
        defer { owned.finishTasksAndInvalidate() }
        return await download.run(owned.dataTask(with: request))
    }

    /// nonisolated so LPLinkMetadata (non-Sendable in macOS 15 SDK) never crosses an
    /// isolation boundary — it is created and consumed entirely within this function.
    private nonisolated static func loadFromNetwork(
        url: URL, authorize: @Sendable (URL) async -> Bool
    ) async throws
    -> URLPreviewResult {
        let host = url.host?.lowercased() ?? ""
        let isExplicitHost = NSFWURLDetector.isBlocklisted(host: host) || NSFWURLDetector.hostContainsExplicitStem(host)

        let provider = LPMetadataProvider()
        provider.shouldFetchSubresources = true
        provider.timeout = isExplicitHost ? 4 : 15

        var meta: LPLinkMetadata?
        do {
            meta = try await provider.startFetchingMetadata(for: url)
        } catch {
            // LPMetadataProvider failed or timed out (e.g. Cloudflare or bot challenge on adult domain).
            // Proceed to HTML head scrape fallback below.
        }

        var title = meta?.title
        let siteName = meta?.value(forKey: "siteName") as? String

        // NSItemProvider is not Sendable in macOS 15 SDK. Box it in @unchecked Sendable
        // for withCheckedContinuation; safe because we never hop threads here.
        struct Box: @unchecked Sendable { let value: NSItemProvider }

        var ogImageData: Data?
        if let imageProvider = meta?.imageProvider {
            let box = Box(value: imageProvider)
            let kind = imageProvider.registeredTypeIdentifiers.contains(UTType.gif.identifier)
                ? UTType.gif.identifier : UTType.image.identifier
            let raw = await withCheckedContinuation { (cont: CheckedContinuation<Data?, Never>) in
                box.value.loadDataRepresentation(forTypeIdentifier: kind) { data, _ in
                    cont.resume(returning: data)
                }
            }
            ogImageData = raw.flatMap { URLMetadataFetcher.processOGImageData($0) }
        }

        var faviconData: Data?
        if let iconProvider = meta?.iconProvider {
            let box = Box(value: iconProvider)
            faviconData = await withCheckedContinuation { cont in
                box.value.loadDataRepresentation(forTypeIdentifier: UTType.png.identifier) { data, _ in
                    cont.resume(returning: data)
                }
            }
        }

        var finalOGImageData = ogImageData
        let needsAnimation = pageNamesAGIF(url) && finalOGImageData?.isGIF != true
        if finalOGImageData == nil || title == nil || needsAnimation {
            let scraped = await scrapePageHead(from: url, session: .shared, authorize: authorize)
            if finalOGImageData == nil || (needsAnimation && scraped.ogImageData?.isGIF == true) {
                finalOGImageData = scraped.ogImageData
            }
            if title == nil {
                title = scraped.title
            }
        }

        if title == nil, siteName == nil, finalOGImageData == nil {
            throw URLError(.badServerResponse)
        }

        return URLPreviewResult(
            title: title,
            ogImageData: finalOGImageData,
            faviconData: faviconData,
            siteName: siteName ?? url.host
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
        // Limit HTML download to 64 KB so large pages are never read entirely
        let download = BoundedDownload(limit: 64 * 1024)
        let owned = URLSession(configuration: session.configuration, delegate: download, delegateQueue: nil)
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
        guard let imageURL = extractOGImageURL(from: html), imageURL != pageURL else {
            return ScrapedPageHead(title: title, ogImageData: nil)
        }

        // The address came out of a page we do not control: it is vetted like the page's own (R-03, S-19).
        guard LinkPreviewEligibility.isEligible(imageURL), await authorize(imageURL) else {
            return ScrapedPageHead(title: title, ogImageData: nil)
        }
        var imgRequest = URLRequest(url: imageURL, timeoutInterval: 10)
        imgRequest.setValue(defaultUserAgent, forHTTPHeaderField: "User-Agent")
        imgRequest.setValue("image/*;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        let imgDownload = BoundedDownload(limit: maxDownloadBytes)
        let imgOwned = URLSession(configuration: session.configuration, delegate: imgDownload, delegateQueue: nil)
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

    /// Decides how raw og:image bytes should be persisted: an animated picture stays animated (as a GIF), anything else
    /// is re-encoded by `thumbnail()`.
    /// Pure function — exposed for unit testing.
    nonisolated static func processOGImageData(_ raw: Data) -> Data? {
        // Scaled and frame-capped, so a card never has to decode a huge animation. A GIF already smaller than its
        // copy is kept as it came; a WebP or PNG animation (what GIPHY sends) is always turned into a GIF.
        if let small = ImageDownsampler.animatedGIF(from: raw, maxPixel: 600, maxFrames: 60),
           !raw.isGIF || small.count <= raw.count
        {
            return small
        }
        if raw.isGIF, raw.count <= maxAnimatedGIFBytes { return raw }
        return URLMetadataFetcher.thumbnail(from: raw, maxBytes: 49_152)
    }

    /// Scales the image down with ImageIO (thread-safe) and compresses as JPEG. Returns nil
    /// if the image can't be decoded or compressed below `maxBytes` at minimum quality.
    nonisolated static func thumbnail(from data: Data, maxBytes: Int) -> Data? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }

        let thumbOptions = [
            kCGImageSourceThumbnailMaxPixelSize: 600,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions) else { return nil }

        for quality in [0.75, 0.55, 0.35] as [Double] {
            let dest = NSMutableData()
            guard let sink = CGImageDestinationCreateWithData(
                dest as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil
            ) else { continue }
            CGImageDestinationAddImage(
                sink, cgImage,
                [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
            )
            guard CGImageDestinationFinalize(sink) else { continue }
            if dest.length <= maxBytes { return dest as Data }
        }
        return nil
    }
}

extension URLMetadataFetcher {
    private func authorizeSecondaryRequest(_ url: URL) async -> Bool {
        guard isEnabled(), !Task.isCancelled else { return false }
        do { try await throttleHostIfNeeded(url.host?.lowercased() ?? "") } catch { return false }
        return isEnabled() && !Task.isCancelled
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
