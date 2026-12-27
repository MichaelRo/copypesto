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
        if case let .data(bytes) = await fetchRemotePictureResult(
            from: address, mayFetch: mayFetch, download: download
        ) {
            return bytes
        }
        return nil
    }

    public func fetchRemotePictureResult(
        from address: URL, mayFetch: @escaping @Sendable () async -> Bool,
        download: @escaping @Sendable (URL) async -> Result<Data?, FetchError>
    ) async
    -> RemoteGIFOutcome {
        guard !Task.isCancelled else { return .failed }
        let url = URLCanonicalizer.canonicalize(address)
        guard !SearchEngineHosts.forbidsAutomatedNetworkFetch(url) else { return .failed }
        if let host = url.host?.lowercased(), isHostInCooldown(host) { return .failed }

        remoteOutcomes = remoteOutcomes.filter { $0.value.until > .now }
        if let recent = remoteOutcomes[url] { return recent.outcome }

        let waiter = UUID()
        let result: RemoteGIFOutcome = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if remoteInFlight[url] != nil {
                    remoteInFlight[url]?.waiters[waiter] = continuation
                    return
                }
                guard remoteInFlight.count < 12 else {
                    continuation.resume(returning: .failed)
                    return
                }
                let task = Task {
                    let outcome = await fetchRemotePictureLimited(from: url, mayFetch: mayFetch, download: download)
                    guard remoteInFlight[url]?.id == waiter,
                          let request = remoteInFlight.removeValue(forKey: url) else { return }
                    for listener in request.waiters.values {
                        listener.resume(returning: outcome)
                    }
                }
                remoteInFlight[url] = RemotePictureRequest(id: waiter, task: task, waiters: [waiter: continuation])
            }
        } onCancel: {
            Task { @MainActor in self.cancelRemoteWaiter(waiter, for: url) }
        }
        guard await mayFetch(), !Task.isCancelled else { return .failed }
        return result
    }

    private func cancelRemoteWaiter(_ id: UUID, for url: URL) {
        guard let listener = remoteInFlight[url]?.waiters.removeValue(forKey: id) else { return }
        if remoteInFlight[url]?.waiters.isEmpty == true {
            remoteInFlight.removeValue(forKey: url)?.task.cancel()
        }
        listener.resume(returning: .failed)
    }

    private func fetchRemotePictureLimited(
        from url: URL, mayFetch: @Sendable () async -> Bool,
        download: @Sendable (URL) async -> Result<Data?, FetchError>
    ) async
    -> RemoteGIFOutcome {
        guard await acquireSlot() else { return .failed }
        defer { releaseSlot() }
        guard await mayFetch(), !Task.isCancelled else { return .failed }
        let host = url.host?.lowercased() ?? ""
        guard !isHostInCooldown(host) else { return .failed }
        do { try await throttleHostIfNeeded(host) } catch { return .failed }
        guard await mayFetch(), !Task.isCancelled else { return .failed }
        let raw = await download(url)
        guard await mayFetch(), !Task.isCancelled else { return .failed }
        let result: RemoteGIFOutcome
        switch raw {
        case let .success(received):
            result = received.map { .data($0) } ?? .failed
        case .failure(.tooLarge):
            result = .tooLarge
        case let .failure(error):
            recordHostCooldown(for: host, error: error)
            result = .failed
        }
        cacheRemoteOutcome(result, for: url)
        return result
    }

    private func cacheRemoteOutcome(_ result: RemoteGIFOutcome, for url: URL) {
        let cachedBytes: Int = if case let .data(bytes) = result { bytes.count } else { 0 }
        // Keep only recent outcomes in memory. Oversized payloads skip the cache rather than evicting every smaller
        // entry (and themselves) immediately; the history still owns the saved image bytes.
        guard cachedBytes <= Self.maxRemoteOutcomeCacheBytes else { return }
        remoteOutcomes[url] = (result, .now + Self.remoteOutcomeTTL)
        while remoteOutcomes.count > 12 || totalRemoteOutcomeBytes() > Self.maxRemoteOutcomeCacheBytes {
            guard let oldest = remoteOutcomes.min(by: { $0.value.until < $1.value.until })?.key else { break }
            remoteOutcomes[oldest] = nil
        }
        scheduleRemoteOutcomeExpiry()
    }

    private func totalRemoteOutcomeBytes() -> Int {
        remoteOutcomes.values.reduce(0) { sum, entry in
            if case let .data(bytes) = entry.outcome { sum + bytes.count } else { sum }
        }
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
