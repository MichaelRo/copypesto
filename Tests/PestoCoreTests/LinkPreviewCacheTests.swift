// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("LinkPreviewCache")
struct LinkPreviewCacheTests {
    private func tempCacheURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-test-cache-\(UUID().uuidString)")
            .appendingPathComponent("metadata-cache.json")
    }

    @Test("stores and retrieves preview entries by URL")
    func storeAndRetrieve() throws {
        let file = tempCacheURL()
        let cache = LinkPreviewCache(fileURL: file)
        let url = try #require(URL(string: "https://example.com/test"))
        let entry = LinkPreviewCache.Entry(
            title: "Test Page",
            siteName: "Example",
            faviconData: Data([1, 2]),
            ogImageData: Data([3, 4])
        )

        cache.store(entry, for: url)
        let retrieved = cache.entry(for: url)

        #expect(retrieved?.title == "Test Page")
        #expect(retrieved?.siteName == "Example")
        #expect(retrieved?.faviconData == Data([1, 2]))
        #expect(retrieved?.ogImageData == Data([3, 4]))
        #expect(retrieved?.isNegative == false)

        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    @Test("expires entries older than TTL")
    func ttlExpiration() throws {
        let file = tempCacheURL()
        let cache = LinkPreviewCache(fileURL: file, ttl: 10)
        let url = try #require(URL(string: "https://example.com/expired"))
        let oldDate = Date.now.addingTimeInterval(-20)
        let entry = LinkPreviewCache.Entry(
            title: "Old Page",
            siteName: "Example",
            faviconData: nil,
            ogImageData: nil,
            fetchedAt: oldDate
        )

        cache.store(entry, for: url)
        #expect(cache.entry(for: url, now: .now) == nil)

        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    @Test("persists across cache instances using same file")
    func persistenceAcrossInstances() throws {
        let file = tempCacheURL()
        let url = try #require(URL(string: "https://example.com/persist"))
        let entry = LinkPreviewCache.Entry(
            title: "Persistent Title",
            siteName: "Persistent Site",
            faviconData: nil,
            ogImageData: nil
        )

        let cache1 = LinkPreviewCache(fileURL: file)
        cache1.store(entry, for: url)

        let cache2 = LinkPreviewCache(fileURL: file)
        let retrieved = cache2.entry(for: url)
        #expect(retrieved?.title == "Persistent Title")
        #expect(retrieved?.siteName == "Persistent Site")

        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    @Test("negative cache entries are retrieved as negative")
    func negativeCaching() throws {
        let file = tempCacheURL()
        let cache = LinkPreviewCache(fileURL: file)
        let url = try #require(URL(string: "https://example.com/404"))
        let entry = LinkPreviewCache.Entry(
            title: nil,
            siteName: nil,
            faviconData: nil,
            ogImageData: nil,
            isNegative: true
        )

        cache.store(entry, for: url)
        let retrieved = cache.entry(for: url)
        #expect(retrieved?.isNegative == true)

        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    @Test("the file on disk holds neither the title nor the address, and an old plaintext cache beside it is removed")
    func sealedOnDisk() throws {
        let directory = tempCacheURL().deletingLastPathComponent()
        let file = directory.appendingPathComponent("metadata-cache.sealed")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let old = directory.appendingPathComponent("metadata-cache.json")
        try Data(#"{"abc":{"title":"Old plaintext title"}}"#.utf8).write(to: old)
        let cache = LinkPreviewCache(fileURL: file)
        let url = try #require(URL(string: "https://private.example.com/secret-plan"))

        cache.store(
            LinkPreviewCache.Entry(title: "Confidential Page Title", siteName: nil, faviconData: nil, ogImageData: nil),
            for: url
        )

        #expect(!FileManager.default.fileExists(atPath: old.path))
        let onDisk = try Data(contentsOf: file)
        #expect(onDisk.range(of: Data("Confidential".utf8)) == nil)
        #expect(onDisk.range(of: Data("secret-plan".utf8)) == nil)
        cache.clear()
        #expect(!FileManager.default.fileExists(atPath: file.path))

        try? FileManager.default.removeItem(at: directory)
    }

    @Test("cache evicts oldest entries when byte budget is exceeded and strips oversized GIFs from disk cache")
    func whenByteBudgetExceededOrImageTooLarge_thenStaysBounded() throws {
        let file = tempCacheURL()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let cache = LinkPreviewCache(fileURL: file)

        let hugeGIF = Data(repeating: 0x47, count: 200_000)
        let gifURL = try #require(URL(string: "https://example.com/big.gif"))
        cache.store(
            LinkPreviewCache.Entry(title: "Big GIF", siteName: "Example", faviconData: nil, ogImageData: hugeGIF),
            for: gifURL
        )
        let retrieved = try #require(cache.entry(for: gifURL))
        #expect(retrieved.title == "Big GIF")
        #expect(retrieved.ogImageData == nil)

        let thumb = Data(repeating: 0xAA, count: 48_000)
        for idx in 0..<120 {
            let url = try #require(URL(string: "https://example.com/page/\(idx)"))
            cache.store(
                LinkPreviewCache.Entry(title: "Page \(idx)", siteName: "Example", faviconData: nil, ogImageData: thumb),
                for: url
            )
        }
        #expect(cache.totalCachedBytes <= LinkPreviewCache.maxTotalBytes)
    }

    @Test("debounced clear never allows an in-flight write to resurrect the deleted file")
    func whenDebouncedCacheClearedWhileWritePending_thenDiskFileStaysDeleted() async throws {
        let file = tempCacheURL()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let cache = LinkPreviewCache(fileURL: file, persistDebounce: .milliseconds(80))
        let url = try #require(URL(string: "https://example.com/debounced"))
        cache.store(
            LinkPreviewCache.Entry(title: "Temp", siteName: nil, faviconData: nil, ogImageData: nil),
            for: url
        )
        cache.clear()
        try await Task.sleep(for: .milliseconds(160))
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test("upgrading from legacy v1 negative cache discards poisoned entries while keeping positive entries")
    func whenLegacyV1NegativeEntryExists_thenDiscardedOnV2Lookup() throws {
        let file = tempCacheURL()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let cache = LinkPreviewCache(fileURL: file)
        let poisonedURL = try #require(URL(string: "https://copypesto.net"))
        let goodURL = try #require(URL(string: "https://swift.org"))
        cache.store(
            LinkPreviewCache.Entry(
                title: nil, siteName: nil, faviconData: nil, ogImageData: nil,
                isNegative: true, schemaVersion: 1
            ),
            for: poisonedURL
        )
        cache.store(
            LinkPreviewCache.Entry(
                title: "Swift.org", siteName: "Swift", faviconData: nil, ogImageData: nil,
                isNegative: false, schemaVersion: 1
            ),
            for: goodURL
        )
        #expect(cache.entry(for: poisonedURL) == nil)
        #expect(cache.entry(for: goodURL)?.title == "Swift.org")
    }
}
