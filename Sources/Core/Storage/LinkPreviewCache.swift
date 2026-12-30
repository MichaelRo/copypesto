// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

public final class LinkPreviewCache: Sendable {
    public static let shared = LinkPreviewCache(persistDebounce: .milliseconds(750))

    /// Schema v2 discarded legacy negative entries poisoned by the old 64 KB HTML cap; v3 also evicts pre-v3 positive
    /// entries holding only Spotify's generic `"Spotify – Web Player"` SPA shell with no cover art.
    public static let currentSchemaVersion = 3
    public static let maxEntries = 500
    /// Caps decoded cache bytes so the double-base64 `SealedFile` envelope stays under ~4 MB on disk.
    public static let maxTotalBytes = 2_200_000
    /// Covers all static JPEG thumbnails (`49_152` bytes) while keeping multi-MB animated GIFs out of the monolithic
    /// metadata cache (animated GIFs live per-clip in `LinkPreviewImageStore`).
    public static let maxEntryImageBytes = 64 * 1024
    public static let defaultNegativeTTL: TimeInterval = 24 * 3600

    public struct Entry: Codable, Sendable {
        public let title: String?
        public let siteName: String?
        public let faviconData: Data?
        public let ogImageData: Data?
        public let fetchedAt: Date
        public let isNegative: Bool
        public let schemaVersion: Int?

        public init(
            title: String?,
            siteName: String?,
            faviconData: Data?,
            ogImageData: Data?,
            fetchedAt: Date = .now,
            isNegative: Bool = false,
            schemaVersion: Int? = LinkPreviewCache.currentSchemaVersion
        ) {
            self.title = title
            self.siteName = siteName
            self.faviconData = faviconData
            self.ogImageData = ogImageData
            self.fetchedAt = fetchedAt
            self.isNegative = isNegative
            self.schemaVersion = schemaVersion
        }
    }

    private struct DiskPayload: Codable {
        let schemaVersion: Int
        let entries: [String: Entry]
    }

    private struct State {
        var entries: [String: Entry] = [:]
        var accessTimes: [String: Date] = [:]
        var totalBytes = 0
        var generation: UInt64 = 0
        var dirty = false
        var writeScheduled = false
    }

    private let file: SealedFile
    private let encryption: BlobEncryption
    private let ttl: TimeInterval
    private let negativeTTL: TimeInterval
    private let persistDebounce: Duration
    private let state = Mutex(State())
    private let ioQueue = DispatchQueue(label: "net.copypesto.link-preview-cache.io", qos: .utility)

    /// The titles and pictures of pages the person copied links to are sealed on disk like the rest of the store
    /// (`SealedFile`), and keyed by a keyed hash of the canonical address, so neither can be read or tested without
    /// the key.
    public init(
        fileURL: URL = AppPaths.supportDirectory
            .appendingPathComponent("link-previews", isDirectory: true)
            .appendingPathComponent("metadata-cache.sealed"),
        ttl: TimeInterval = 14 * 24 * 3600,
        negativeTTL: TimeInterval = LinkPreviewCache.defaultNegativeTTL,
        encryption: BlobEncryption = BlobEncryption(),
        persistDebounce: Duration = .zero
    ) {
        file = SealedFile(url: fileURL, encryption: encryption)
        self.encryption = encryption
        self.ttl = ttl
        self.negativeTTL = negativeTTL
        self.persistDebounce = persistDebounce
        Self.removePlaintextCacheOfOlderVersions(beside: fileURL)
        loadFromDisk()
    }

    public var totalCachedBytes: Int {
        state.withLock { $0.totalBytes }
    }

    public func entry(for url: URL, now: Date = .now) -> Entry? {
        let cacheKey = key(for: url)
        let (found, needsPersist): (Entry?, Bool) = state.withLock { current in
            guard let entry = current.entries[cacheKey] else { return (nil, false) }
            let version = entry.schemaVersion ?? 1
            if version < Self.currentSchemaVersion,
               entry.isNegative || ClipboardItem.isPoisonedSpotifyShell(
                   title: entry.title, hasImage: entry.ogImageData != nil
               )
            {
                Self.removeEntry(forKey: cacheKey, in: &current)
                return (nil, true)
            }
            let effectiveTTL = entry.isNegative ? min(ttl, negativeTTL) : ttl
            if now.timeIntervalSince(entry.fetchedAt) > effectiveTTL {
                Self.removeEntry(forKey: cacheKey, in: &current)
                return (nil, true)
            }
            current.accessTimes[cacheKey] = now
            return (entry, false)
        }
        if needsPersist { schedulePersist() }
        return found
    }

    public func store(_ entry: Entry, for url: URL) {
        let cacheKey = key(for: url)
        let bounded = Self.boundedEntry(entry)
        state.withLock { current in
            Self.insert(bounded, forKey: cacheKey, in: &current)
            Self.evictIfNeeded(in: &current)
        }
        schedulePersist()
    }

    public func remove(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let keys = urls.map(key(for:))
        let changed: Bool = state.withLock { current in
            var removedAny = false
            for cacheKey in keys where current.entries[cacheKey] != nil {
                Self.removeEntry(forKey: cacheKey, in: &current)
                removedAny = true
            }
            return removedAny
        }
        if changed { schedulePersist() }
    }

    public func clear() {
        state.withLock { current in
            current.entries.removeAll()
            current.accessTimes.removeAll()
            current.totalBytes = 0
            current.generation &+= 1
            current.dirty = false
            current.writeScheduled = false
        }
        ioQueue.sync {
            file.remove()
        }
    }

    public func flush() {
        ioQueue.sync {
            for _ in 0..<4 {
                guard state.withLock({ $0.dirty }) else { break }
                persistSnapshotIfDirty()
            }
        }
    }

    private func key(for url: URL) -> String {
        let canonical = URLCanonicalizer.canonicalize(url).absoluteString
        let plain = Data(canonical.utf8).sha256Hex
        return ContentHash.stored(plain, key: try? encryption.loadOrCreateKey())
    }

    private static func boundedEntry(_ entry: Entry) -> Entry {
        let imageData: Data? = if let data = entry.ogImageData, data.count <= maxEntryImageBytes {
            data
        } else {
            nil
        }
        let faviconData: Data? = if let data = entry.faviconData, data.count <= maxEntryImageBytes {
            data
        } else {
            nil
        }
        return Entry(
            title: entry.title,
            siteName: entry.siteName,
            faviconData: faviconData,
            ogImageData: imageData,
            fetchedAt: entry.fetchedAt,
            isNegative: entry.isNegative,
            schemaVersion: entry.schemaVersion ?? currentSchemaVersion
        )
    }

    private static func byteCost(of entry: Entry) -> Int {
        (entry.title?.utf8.count ?? 0)
            + (entry.siteName?.utf8.count ?? 0)
            + (entry.faviconData?.count ?? 0)
            + (entry.ogImageData?.count ?? 0)
            + 128
    }

    private static func insert(_ entry: Entry, forKey cacheKey: String, in state: inout State) {
        if let existing = state.entries[cacheKey] {
            state.totalBytes = max(0, state.totalBytes - byteCost(of: existing))
        }
        state.entries[cacheKey] = entry
        state.accessTimes[cacheKey] = entry.fetchedAt
        state.totalBytes += byteCost(of: entry)
        state.generation &+= 1
        state.dirty = true
    }

    private static func removeEntry(forKey cacheKey: String, in state: inout State) {
        if let existing = state.entries.removeValue(forKey: cacheKey) {
            state.totalBytes = max(0, state.totalBytes - byteCost(of: existing))
        }
        state.accessTimes.removeValue(forKey: cacheKey)
        state.generation &+= 1
        state.dirty = true
    }

    private static func evictIfNeeded(in state: inout State) {
        guard state.entries.count > maxEntries || state.totalBytes > maxTotalBytes else { return }
        let orderedKeys = state.entries.keys.sorted { lhs, rhs in
            let leftDate = state.accessTimes[lhs] ?? state.entries[lhs]?.fetchedAt ?? .distantPast
            let rightDate = state.accessTimes[rhs] ?? state.entries[rhs]?.fetchedAt ?? .distantPast
            return leftDate < rightDate
        }
        for cacheKey in orderedKeys {
            guard state.entries.count > maxEntries || state.totalBytes > maxTotalBytes else { break }
            if let removed = state.entries.removeValue(forKey: cacheKey) {
                state.totalBytes = max(0, state.totalBytes - byteCost(of: removed))
            }
            state.accessTimes.removeValue(forKey: cacheKey)
        }
    }

    private func schedulePersist() {
        if persistDebounce <= .zero {
            flush()
            return
        }
        let shouldSchedule: Bool = state.withLock { current in
            guard !current.writeScheduled else { return false }
            current.writeScheduled = true
            return true
        }
        guard shouldSchedule else { return }
        let seconds = Double(persistDebounce.components.seconds)
            + Double(persistDebounce.components.attoseconds) / 1e18
        ioQueue.asyncAfter(deadline: .now() + max(0.01, seconds)) { [weak self] in
            self?.runScheduledFlush()
        }
    }

    private func runScheduledFlush() {
        state.withLock { $0.writeScheduled = false }
        persistSnapshotIfDirty()
        let needsAnother = state.withLock { $0.dirty && !$0.writeScheduled }
        if needsAnother { schedulePersist() }
    }

    private func persistSnapshotIfDirty() {
        let snapshot: (entries: [String: Entry], generation: UInt64)? = state.withLock { current in
            guard current.dirty else { return nil }
            return (current.entries, current.generation)
        }
        guard let snapshot else { return }
        let payload = DiskPayload(schemaVersion: Self.currentSchemaVersion, entries: snapshot.entries)
        guard let encoded = try? JSONEncoder().encode(payload) else { return }
        let stillValid = state.withLock { $0.generation == snapshot.generation }
        guard stillValid else { return }
        try? file.write(encoded)
        state.withLock { current in
            if current.generation == snapshot.generation {
                current.dirty = false
            }
        }
    }

    /// Before the cache was sealed it was `metadata-cache.json`, readable by anyone with the file.
    private static func removePlaintextCacheOfOlderVersions(beside sealed: URL) {
        let legacy = sealed.deletingLastPathComponent().appendingPathComponent("metadata-cache.json")
        guard legacy.standardizedFileURL != sealed.standardizedFileURL else { return }
        try? FileManager.default.removeItem(at: legacy)
    }

    private func loadFromDisk() {
        guard let data = file.read() else { return }
        let loadedEntries: [String: Entry]
        if let payload = try? JSONDecoder().decode(DiskPayload.self, from: data) {
            if payload.schemaVersion < Self.currentSchemaVersion {
                loadedEntries = payload.entries.filter {
                    !$0.value.isNegative && !ClipboardItem.isPoisonedSpotifyShell(
                        title: $0.value.title, hasImage: $0.value.ogImageData != nil
                    )
                }
            } else {
                loadedEntries = payload.entries
            }
        } else if let legacy = try? JSONDecoder().decode([String: Entry].self, from: data) {
            // Upgrade from v1: discard poisoned negative entries and Spotify shell entries, keep valid positive
            // entries.
            loadedEntries = legacy.filter {
                !$0.value.isNegative && !ClipboardItem.isPoisonedSpotifyShell(
                    title: $0.value.title, hasImage: $0.value.ogImageData != nil
                )
            }
        } else {
            return
        }
        state.withLock { current in
            for (cacheKey, entry) in loadedEntries {
                let bounded = Self.boundedEntry(entry)
                current.entries[cacheKey] = bounded
                current.accessTimes[cacheKey] = bounded.fetchedAt
                current.totalBytes += Self.byteCost(of: bounded)
            }
            Self.evictIfNeeded(in: &current)
        }
    }
}
