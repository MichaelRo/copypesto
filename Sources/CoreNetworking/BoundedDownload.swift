// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import Synchronization

/// Collects a response body in the chunks the network delivers, enforcing byte bounds, redirect host/SSRF checks, and
/// post-connect DNS-rebinding verification (`didFinishCollecting metrics`).
///
/// In `.rejectOverLimit` mode (binary images/GIFs), exceeding `limit` cancels and fails.
/// In `.prefixUntilHeadEnd` mode (HTML metadata scraping), reading stops as soon as `</head>` (or `<body`) arrives
/// or `limit` bytes are buffered; the task is cancelled and completion waits for `didFinishCollecting metrics` so
/// DNS-rebinding SSRF verification is never bypassed on early stop.
public final class BoundedDownload: NSObject, URLSessionDataDelegate, Sendable {
    public enum Mode: Sendable {
        case rejectOverLimit
        case prefixUntilHeadEnd
    }

    public enum Failure: Error, Equatable, Sendable {
        case httpStatus(Int, retryAfter: TimeInterval?)
        case blockedRedirect
        case ssrfBlocked
        case exceededLimit
        case unsupportedContentType
        case cancelled
        case transport(URLError.Code)
    }

    public enum Outcome: Sendable {
        case success(data: Data, finalURL: URL?)
        case failure(Failure)
    }

    private struct State {
        var data = Data()
        var finalURL: URL?
        var continuation: CheckedContinuation<Outcome, Never>?
        var finished = false
        var stoppedEarly = false
        var externallyCancelled = false
        var metricsCollected = false
        var privatePeerSeen = false
        var missingNetworkAddress = false
    }

    private final class SharedSessionRouter: NSObject, URLSessionDataDelegate, Sendable {
        let delegates = Mutex<[Int: BoundedDownload]>([:])

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
        ) {
            guard let target = delegates.withLock({ $0[dataTask.taskIdentifier] }) else {
                completionHandler(.cancel)
                return
            }
            target.urlSession(
                session, dataTask: dataTask, didReceive: response, completionHandler: completionHandler
            )
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            guard let target = delegates.withLock({ $0[task.taskIdentifier] }) else {
                completionHandler(nil)
                return
            }
            target.urlSession(
                session, task: task, willPerformHTTPRedirection: response, newRequest: request,
                completionHandler: completionHandler
            )
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            delegates.withLock { $0[dataTask.taskIdentifier] }?.urlSession(
                session,
                dataTask: dataTask,
                didReceive: data
            )
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            didFinishCollecting metrics: URLSessionTaskMetrics
        ) {
            delegates.withLock { $0[task.taskIdentifier] }?.urlSession(
                session,
                task: task,
                didFinishCollecting: metrics
            )
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
            let target = delegates.withLock { $0.removeValue(forKey: task.taskIdentifier) }
            target?.urlSession(session, task: task, didCompleteWithError: error)
        }
    }

    /// Reuses a single cookieless ephemeral `URLSession` across production downloads so same-origin HTML + `og:image`
    /// requests share HTTP/2 and TLS connections instead of allocating new sessions per request.
    private final class SharedSession: Sendable {
        static let shared = SharedSession()

        private let router = SharedSessionRouter()
        private let session: URLSession

        private init() {
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.httpCookieStorage = nil
            config.urlCredentialStorage = nil
            config.httpShouldSetCookies = false
            config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            config.timeoutIntervalForResource = 15
            config.httpMaximumConnectionsPerHost = 2
            session = URLSession(configuration: config, delegate: router, delegateQueue: nil)
        }

        func run(_ request: URLRequest, using download: BoundedDownload) async -> Outcome {
            let task = session.dataTask(with: request)
            let taskID = task.taskIdentifier
            router.delegates.withLock { $0[taskID] = download }
            defer { router.delegates.withLock { _ = $0.removeValue(forKey: taskID) } }
            return await download.runOutcome(task)
        }
    }

    private static let nonHTMLContentTypePrefixes = [
        "video/", "audio/", "image/", "font/",
        "application/octet-stream", "application/pdf", "application/zip", "application/gzip"
    ]

    private let limit: Int
    private let mode: Mode
    private let state = Mutex(State())

    public init(limit: Int, mode: Mode = .rejectOverLimit) {
        self.limit = limit
        self.mode = mode
    }

    public func run(_ task: URLSessionDataTask) async -> Data? {
        switch await runOutcome(task) {
        case let .success(data, _): data
        case .failure: nil
        }
    }

    public func runOutcome(_ task: URLSessionDataTask) async -> Outcome {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let alreadyCancelled: Bool = state.withLock { current in
                    if current.externallyCancelled { return true }
                    current.continuation = continuation
                    return false
                }
                if alreadyCancelled {
                    continuation.resume(returning: .failure(.cancelled))
                    return
                }
                task.resume()
            }
        } onCancel: {
            state.withLock { current in
                current.externallyCancelled = true
                current.data = Data()
            }
            task.cancel()
        }
    }

    /// Runs `request` on the shared cookieless ephemeral session in production (`session === URLSession.shared`), or on
    /// a transient ephemeral session preserving custom `protocolClasses` when a test supplies a stubbed session.
    public static func run(
        request: URLRequest,
        limit: Int,
        mode: Mode = .rejectOverLimit,
        timeoutForResource: TimeInterval = 15,
        session: URLSession = .shared
    ) async
    -> Outcome {
        let download = BoundedDownload(limit: limit, mode: mode)
        if session === URLSession.shared {
            return await SharedSession.shared.run(request, using: download)
        }
        let configuration = URLMetadataFetcher.ephemeralConfiguration(from: session.configuration)
        configuration.timeoutIntervalForResource = timeoutForResource
        let owned = URLSession(configuration: configuration, delegate: download, delegateQueue: nil)
        defer { owned.finishTasksAndInvalidate() }
        return await download.runOutcome(owned.dataTask(with: request))
    }

    public func urlSession(
        _: URLSession,
        dataTask _: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            finish(.failure(.transport(.badServerResponse)))
            completionHandler(.cancel)
            return
        }
        guard http.statusCode == 200 else {
            let retryAfter = Self.parseRetryAfter(http.value(forHTTPHeaderField: "Retry-After"))
            finish(.failure(.httpStatus(http.statusCode, retryAfter: retryAfter)))
            completionHandler(.cancel)
            return
        }
        if mode == .prefixUntilHeadEnd, let contentType = http.value(forHTTPHeaderField: "Content-Type")?.lowercased(),
           Self.nonHTMLContentTypePrefixes.contains(where: { contentType.hasPrefix($0) })
        {
            finish(.failure(.unsupportedContentType))
            completionHandler(.cancel)
            return
        }
        if mode == .rejectOverLimit, response.expectedContentLength > Int64(limit) {
            finish(.failure(.exceededLimit))
            completionHandler(.cancel)
            return
        }
        state.withLock { current in
            current.finalURL = response.url
            if response.expectedContentLength > 0 {
                let capped = min(Int(min(response.expectedContentLength, Int64(Int.max))), limit)
                current.data.reserveCapacity(capped)
            }
        }
        completionHandler(.allow)
    }

    /// A public page can redirect to an address on this Mac, its network, or a search/CAPTCHA surface, so every hop is
    /// judged like the first.
    public static func allowsRedirect(to url: URL?) -> Bool {
        guard let url,
              LinkPreviewEligibility.isEligible(url),
              !SearchEngineHosts.forbidsAutomatedNetworkFetch(url) else { return false }
        return LinkPreviewEligibility.hasOnlyPublicResolvedAddresses(url.host ?? "")
    }

    /// Drops the response body if DNS rebinding caused `URLSession` to connect to a private/loopback/link-local
    /// peer IP (or if a `.networkLoad` transaction fails to report a peer IP). Note: `didFinishCollecting` runs after
    /// the socket exchange, so this blocks response exfiltration/parsing rather than the outbound connection itself.
    public static func shouldBlock(
        transactions: [(fetchType: URLSessionTaskMetrics.ResourceFetchType, remoteAddress: String?)]
    )
    -> Bool {
        transactions.contains { transaction in
            if transaction.fetchType == .networkLoad {
                guard let address = transaction.remoteAddress, !address.isEmpty else { return true }
                return LinkPreviewEligibility.isPrivateIPAddress(address)
            }
            guard let address = transaction.remoteAddress, !address.isEmpty else { return false }
            return LinkPreviewEligibility.isPrivateIPAddress(address)
        }
    }

    /// Rejects non-empty peer IPs that fall in private/loopback/link-local ranges.
    public static func hasPrivateRemoteAddress(in addresses: [String?]) -> Bool {
        addresses.contains { address in
            guard let address, !address.isEmpty else { return false }
            return LinkPreviewEligibility.isPrivateIPAddress(address)
        }
    }

    public func urlSession(
        _: URLSession,
        task _: URLSessionTask,
        willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let target = request.url,
              LinkPreviewEligibility.isEligible(target),
              !SearchEngineHosts.forbidsAutomatedNetworkFetch(target),
              let host = target.host, !host.isEmpty else
        {
            finish(.failure(.blockedRedirect))
            completionHandler(nil)
            return
        }
        Task { [weak self] in
            let allowed = await LinkPreviewEligibility.hasOnlyPublicResolvedAddressesAsync(host)
            guard allowed else {
                self?.finish(.failure(.blockedRedirect))
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }
    }

    public func urlSession(_: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        enum Action {
            case keepGoing
            case failExceeded
            case stopEarly
        }
        let action: Action = state.withLock { current in
            guard !current.finished, !current.stoppedEarly, !current.externallyCancelled else { return .keepGoing }
            switch mode {
            case .rejectOverLimit:
                if current.data.count + chunk.count > limit { return .failExceeded }
                current.data.append(chunk)
                return .keepGoing
            case .prefixUntilHeadEnd:
                let prevCount = current.data.count
                let remaining = max(0, limit - prevCount)
                if remaining > 0 {
                    current.data.append(chunk.prefix(remaining))
                }
                let scanStart = max(0, prevCount - 8)
                if Self.containsHeadEnd(in: current.data, from: scanStart) || current.data.count >= limit {
                    current.stoppedEarly = true
                    return .stopEarly
                }
                return .keepGoing
            }
        }
        switch action {
        case .keepGoing:
            break
        case .failExceeded:
            finish(.failure(.exceededLimit))
            dataTask.cancel()
        case .stopEarly:
            // Do NOT call `finish` yet: wait for `didFinishCollecting metrics` + `didCompleteWithError` so
            // DNS-rebinding
            // SSRF checks run before any bytes are returned.
            dataTask.cancel()
        }
    }

    public func urlSession(
        _: URLSession,
        task _: URLSessionTask,
        didFinishCollecting metrics: URLSessionTaskMetrics
    ) {
        let transactions = metrics.transactionMetrics.map { ($0.resourceFetchType, $0.remoteAddress) }
        recordMetrics(transactions: transactions)
    }

    /// Exposed for unit tests simulating DNS-rebinding / metrics ordering without real sockets.
    func recordMetrics(transactions: [(fetchType: URLSessionTaskMetrics.ResourceFetchType, remoteAddress: String?)]) {
        let hasPrivate = Self.hasPrivateRemoteAddress(in: transactions.map(\.remoteAddress))
        let missingAddress = transactions.contains { transaction in
            transaction.fetchType == .networkLoad && (transaction.remoteAddress?.isEmpty ?? true)
        }
        state.withLock { current in
            current.metricsCollected = true
            if hasPrivate {
                current.privatePeerSeen = true
                current.data = Data()
            }
            if missingAddress {
                current.missingNetworkAddress = true
            }
        }
    }

    public func urlSession(_: URLSession, task _: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let outcome: Outcome = state.withLock { current in
            if current.externallyCancelled { return .failure(.cancelled) }
            if current.privatePeerSeen { return .failure(.ssrfBlocked) }
            if let error, !(current.stoppedEarly && Self.isCancelledError(error)) {
                let code = (error as? URLError)?.code ?? URLError.Code(rawValue: (error as NSError).code)
                return .failure(.transport(code))
            }
            if current.missingNetworkAddress || !current.metricsCollected { return .failure(.ssrfBlocked) }
            return .success(data: current.data, finalURL: current.finalURL)
        }
        finish(outcome)
    }

    private func finish(_ result: Outcome) {
        let continuation = state.withLock { current -> CheckedContinuation<Outcome, Never>? in
            guard !current.finished else { return nil }
            current.finished = true
            current.data = Data()
            return current.continuation
        }
        continuation?.resume(returning: result)
    }

    /// Handles Swift 6 / ObjC NSError bridging where `(error as? URLError)?.code == .cancelled` can be false.
    static func isCancelledError(_ error: any Error) -> Bool {
        if (error as? URLError)?.code == .cancelled { return true }
        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
    }

    /// Scans ASCII bytes case-insensitively for `</head>` or `<body` without allocating a String.
    static func containsHeadEnd(in data: Data, from startIndex: Int) -> Bool {
        let endHead: [UInt8] = [0x3C, 0x2F, 0x68, 0x65, 0x61, 0x64, 0x3E] // </head>
        let startBody: [UInt8] = [0x3C, 0x62, 0x6F, 0x64, 0x79] // <body
        return data.withUnsafeBytes { raw -> Bool in
            guard let bytes = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
            let count = raw.count
            let start = max(0, startIndex)
            guard start < count else { return false }
            for index in start..<count where bytes[index] == 0x3C { // '<'
                if matchesASCII(bytes, count: count, at: index, pattern: endHead) { return true }
                if matchesASCII(bytes, count: count, at: index, pattern: startBody) {
                    let after = index + startBody.count
                    if after < count {
                        let next = bytes[after]
                        if next == 0x3E || next == 0x20 || next == 0x09 || next == 0x0A || next == 0x0D || next ==
                            0x2F
                        {
                            return true
                        }
                    }
                }
            }
            return false
        }
    }

    private static func matchesASCII(
        _ bytes: UnsafePointer<UInt8>, count: Int, at offset: Int, pattern: [UInt8]
    )
    -> Bool {
        guard offset + pattern.count <= count else { return false }
        for idx in 0..<pattern.count {
            var byte = bytes[offset + idx]
            if byte >= 0x41, byte <= 0x5A { byte |= 0x20 } // ASCII lowercase
            if byte != pattern[idx] { return false }
        }
        return true
    }

    static func parseRetryAfter(_ header: String?) -> TimeInterval? {
        guard let raw = header?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if let seconds = Double(raw), seconds.isFinite, seconds >= 0 { return seconds }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        if let date = formatter.date(from: raw) {
            return max(0, date.timeIntervalSinceNow)
        }
        return nil
    }
}
