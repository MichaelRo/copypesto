// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

extension URLMetadataFetcher {
    func cachedPreview(for canonical: URL) -> URLPreviewResult? {
        if let cached = cache[canonical] {
            promoteInCacheOrder(canonical)
            return cached
        }
        guard let entry = linkPreviewCache?.entry(for: canonical) else { return nil }
        if entry.isNegative {
            let empty = URLPreviewResult(title: nil, ogImageData: nil, faviconData: nil, siteName: nil)
            remember(empty, for: canonical)
            return empty
        }
        let result = URLPreviewResult(
            title: entry.title, ogImageData: entry.ogImageData, faviconData: entry.faviconData, siteName: entry.siteName
        )
        remember(result, for: canonical)
        return result
    }

    func cachePreview(_ result: URLPreviewResult, canonical: URL, isNegative: Bool) {
        remember(result, for: canonical)
        let entry = LinkPreviewCache.Entry(
            title: result.title,
            siteName: result.siteName,
            faviconData: result.faviconData,
            ogImageData: result.ogImageData,
            isNegative: isNegative
        )
        linkPreviewCache?.store(entry, for: canonical)
    }

    func remember(_ result: URLPreviewResult, for url: URL) {
        let cost = Self.previewByteCost(result)
        guard cost <= Self.maxSingleMemoryCacheBytes else { return }
        if let existing = cache[url] {
            cachedBytes = max(0, cachedBytes - Self.previewByteCost(existing))
            promoteInCacheOrder(url)
        } else {
            cacheOrder.append(url)
        }
        cache[url] = result
        cachedBytes += cost
        while cacheOrder.count > Self.maxCachedPreviews || cachedBytes > Self.maxCachedBytes {
            guard !cacheOrder.isEmpty else { break }
            let oldest = cacheOrder.removeFirst()
            if let removed = cache.removeValue(forKey: oldest) {
                cachedBytes = max(0, cachedBytes - Self.previewByteCost(removed))
            }
        }
    }

    private func promoteInCacheOrder(_ url: URL) {
        if let idx = cacheOrder.firstIndex(of: url) {
            cacheOrder.remove(at: idx)
            cacheOrder.append(url)
        }
    }

    private nonisolated static func previewByteCost(_ result: URLPreviewResult) -> Int {
        (result.title?.utf8.count ?? 0)
            + (result.siteName?.utf8.count ?? 0)
            + (result.faviconData?.count ?? 0)
            + (result.ogImageData?.count ?? 0)
            + 64
    }

    func isHostInCooldown(_ host: String) -> Bool {
        guard !host.isEmpty, let cooldown = hostCooldowns[host] else { return false }
        return cooldown.until > .now
    }

    func recordHostCooldown(for host: String, error: any Error) {
        guard !host.isEmpty else { return }
        let now = ContinuousClock.now
        let previousStrikes = hostCooldowns[host]?.strikes ?? 0
        switch error {
        case let FetchError.rateLimited(_, retryAfter):
            let strikes = min(previousStrikes + 1, 3)
            let fallbackSeconds: Double = switch strikes {
            case 1: 300
            case 2: 900
            default: 3600
            }
            let clamped = retryAfter.map { max(60, min($0, 1800)) } ?? fallbackSeconds
            hostCooldowns[host] = HostCooldown(until: now + .seconds(clamped), strikes: strikes)
        case FetchError.blocked:
            hostCooldowns[host] = HostCooldown(until: now + .seconds(1800), strikes: min(previousStrikes + 1, 3))
        default:
            return
        }
        if hostCooldowns.count > 100 {
            hostCooldowns = hostCooldowns.filter { $0.value.until > now }
            while hostCooldowns.count > 100,
                  let earliest = hostCooldowns.min(by: { $0.value.until < $1.value.until })?.key
            {
                hostCooldowns.removeValue(forKey: earliest)
            }
        }
    }

    func clearHostCooldown(for host: String) {
        hostCooldowns.removeValue(forKey: host)
    }

    func throttleHostIfNeeded(_ host: String) async throws {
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
            while lastHostFetchTime.count > 100,
                  let earliest = lastHostFetchTime.min(by: { $0.value < $1.value })?.key
            {
                lastHostFetchTime.removeValue(forKey: earliest)
            }
        }
    }

    func acquireSlot() async -> Bool {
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

    func releaseSlot() {
        if waiting.isEmpty {
            running -= 1
        } else {
            waiting.removeFirst().continuation.resume(returning: true)
        }
    }

    func authorizeSecondaryRequest(_ url: URL, mayContinue: @MainActor () -> Bool) async -> Bool {
        guard isEnabled(), mayContinue(), !Task.isCancelled else { return false }
        guard !SearchEngineHosts.forbidsAutomatedNetworkFetch(url) else { return false }
        let host = url.host?.lowercased() ?? ""
        guard !isHostInCooldown(host) else { return false }
        do { try await throttleHostIfNeeded(host) } catch { return false }
        return isEnabled() && mayContinue() && !Task.isCancelled
    }

    /// How long a remote picture outcome (hit or failure) stays cached in memory so repeated copies or retries do not
    /// re-hit the host. Bounded by `maxDownloadBytes` and cleared on lock/clear.
    public static let remoteOutcomeTTL: Duration = .seconds(600)

    public nonisolated static func downloadPictureOutcome(
        from url: URL, accept: String = "image/gif,image/webp,image/*;q=0.8", session: URLSession = .shared
    ) async
    -> Result<Data?, FetchError> {
        guard !SearchEngineHosts.forbidsAutomatedNetworkFetch(url) else { return .failure(.blocked) }
        if session === URLSession.shared, let backend = MediaFetching.current {
            return await .success(backend.downloadPicture(from: url, accept: accept))
        }
        guard LinkPreviewEligibility.isEligible(url),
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

    func fetchRemotePicture(
        from address: URL, mayFetch: @escaping @Sendable () async -> Bool,
        download: @escaping @Sendable (URL) async -> Data?
    ) async
    -> Data? {
        await fetchRemotePictureOutcome(from: address, mayFetch: mayFetch, download: { url in
            await .success(download(url))
        })
    }

    public func fetchRemotePictureOutcome(
        from address: URL, mayFetch: @escaping @Sendable () async -> Bool,
        download: @escaping @Sendable (URL) async -> Result<Data?, FetchError>
    ) async
    -> Data? {
        guard !Task.isCancelled else { return nil }
        let url = URLCanonicalizer.canonicalize(address)
        guard !SearchEngineHosts.forbidsAutomatedNetworkFetch(url) else { return nil }
        if let host = url.host?.lowercased(), isHostInCooldown(host) { return nil }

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
        from url: URL, mayFetch: @Sendable () async -> Bool,
        download: @Sendable (URL) async -> Result<Data?, FetchError>
    ) async
    -> Data? {
        guard await acquireSlot() else { return nil }
        defer { releaseSlot() }
        guard await mayFetch(), !Task.isCancelled else { return nil }
        let host = url.host?.lowercased() ?? ""
        guard !isHostInCooldown(host) else { return nil }
        do { try await throttleHostIfNeeded(host) } catch { return nil }
        guard await mayFetch(), !Task.isCancelled else { return nil }
        let outcome = await download(url)
        guard await mayFetch(), !Task.isCancelled else { return nil }
        let data: Data?
        switch outcome {
        case let .success(received):
            data = received
        case let .failure(error):
            recordHostCooldown(for: host, error: error)
            data = nil
        }
        // Keep only recent outcomes in memory. The history still owns the saved image bytes.
        remoteOutcomes[url] = (data, .now + Self.remoteOutcomeTTL)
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
