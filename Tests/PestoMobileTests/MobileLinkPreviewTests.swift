// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Testing
@testable import PestoCore
@testable import PestoCoreNetworking
@testable import PestoMobile

@Suite("A link card's preview is fetched once, under the switch, never while locked")
@MainActor
struct MobileLinkPreviewTests {
    private final class Calls {
        var urls: [URL] = []
    }

    private struct Fixture {
        let library: MobileTestLibrary
        let calls: Calls
        let images: LinkPreviewImageStore
        let folder: URL
    }

    @Test("a saved preview is unavailable after the same clip's URL is edited")
    func whenTheURLRevisionChanges_thenPreviewDropsTheOldActions() async throws {
        let fixture = try await fixture(enabled: false)
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let item = try await fixture.library.add("https://example.com/original")
        let original = ClipPreviewView.LoadKey(item: item, allowed: true, linkPreviews: false)
        let content = try #require(ClipContent.of(item))
        let preview = ClipPreviewView.Loaded(key: original, content: content)
        #expect(preview.matching(original)?.content != nil)

        let id = item.id
        let updatedURL = "https://example.com/edited"
        #expect(await fixture.library.state.editText(of: item, to: updatedURL))
        try await fixture.library.refreshed()
        let updated = try #require(fixture.library.store.item(for: id))
        let edited = ClipPreviewView.LoadKey(item: updated, allowed: true, linkPreviews: false)
        #expect(preview.matching(edited) == nil)
        #expect(ClipContent.of(updated)?.plainText == updatedURL)
    }

    private func fixture(enabled: Bool) async throws -> Fixture {
        let library = try await MobileTestLibrary()
        let calls = Calls()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-mobile-previews-\(UUID().uuidString)", isDirectory: true)
        let key = SymmetricKey(size: .bits256)
        let images = LinkPreviewImageStore(directory: folder, key: { key })
        let page = URLPreviewResult(
            title: "Basil, grown at home", ogImageData: Data([1, 2, 3]), faviconData: nil, siteName: "Basil Weekly"
        )
        library.state.linkPreviewLoader = LinkPreviewLoader(
            fetch: { url in
                calls.urls.append(url)
                return page
            },
            images: images, isEnabled: { enabled }, nsfwMode: { .show }
        )
        return Fixture(library: library, calls: calls, images: images, folder: folder)
    }

    @Test("with the switch on, the title, site and picture are stored once and the clip is marked fetched")
    func whenOn_thenFetchedAndStoredOnce() async throws {
        let fixture = try await fixture(enabled: true)
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let item = try await fixture.library.add("https://www.example.com/basil")

        let stored = await fixture.library.state.loadLinkPreview(for: item)
        let again = await fixture.library.state.loadLinkPreview(for: item)

        #expect(stored)
        #expect(!again)
        #expect(fixture.calls.urls.count == 1)
        #expect(item.ogTitle == "Basil, grown at home")
        #expect(item.ogSiteName == "Basil Weekly")
        #expect(item.linkPreviewFetched)
        #expect(fixture.images.load(for: item.id) == Data([1, 2, 3]))
    }

    @Test("with the switch off nothing is fetched and the clip stays unfetched")
    func whenOff_thenNoRequest() async throws {
        let fixture = try await fixture(enabled: false)
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let item = try await fixture.library.add("https://www.example.com/basil")

        #expect(await !fixture.library.state.loadLinkPreview(for: item))
        #expect(fixture.calls.urls.isEmpty)
        #expect(!item.linkPreviewFetched)
    }

    @Test("a locked history causes no request")
    func whenLocked_thenNoRequest() async throws {
        let library = try await MobileTestLibrary()
        let item = try await library.add("https://www.example.com/basil")

        #expect(LinkPreviewLoader.address(for: item, isEnabled: true, isHistoryLocked: true) == nil)
        #expect(LinkPreviewLoader.address(for: item, isEnabled: true, isHistoryLocked: false) != nil)
        #expect(LinkPreviewLoader.address(for: item, isEnabled: false, isHistoryLocked: false) == nil)
    }

    @Test("a private address is never fetched")
    func whenAddressIsLocal_thenNoRequest() async throws {
        let fixture = try await fixture(enabled: true)
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let item = try await fixture.library.add("http://192.168.1.10/router")

        #expect(await !fixture.library.state.loadLinkPreview(for: item))
        #expect(fixture.calls.urls.isEmpty)
    }

    @Test("a permanent failed fetch is marked and not retried")
    func whenTheFetchFailsPermanently_thenItIsMarkedAndNotRetried() async throws {
        let library = try await MobileTestLibrary()
        let calls = Calls()
        library.state.linkPreviewLoader = LinkPreviewLoader(
            fetch: { url in
                calls.urls.append(url)
                throw URLError(.badURL)
            },
            isEnabled: { true }, nsfwMode: { .show }
        )
        let item = try await library.add("https://www.example.com/missing")

        _ = await library.state.loadLinkPreview(for: item)
        _ = await library.state.loadLinkPreview(for: item)

        #expect(calls.urls.count == 1)
        #expect(item.linkPreviewFetched)
    }

    @Test("a transient failure leaves the clip unfetched so it retries later")
    func whenTransientFetchFails_thenItRetriesNextTime() async throws {
        let library = try await MobileTestLibrary()
        let calls = Calls()
        var fail = true
        let recovered = URLPreviewResult(
            title: "Recovered", ogImageData: Data([1, 2, 3]), faviconData: nil, siteName: "Example"
        )
        library.state.linkPreviewLoader = LinkPreviewLoader(
            fetch: { url in
                calls.urls.append(url)
                if fail { throw URLError(.notConnectedToInternet) }
                return recovered
            },
            isEnabled: { true }, nsfwMode: { .show }
        )
        let item = try await library.add("https://www.example.com/retry")

        _ = await library.state.loadLinkPreview(for: item)
        #expect(!item.linkPreviewFetched)

        fail = false
        _ = await library.state.loadLinkPreview(for: item)
        #expect(calls.urls.count == 2)
        #expect(item.linkPreviewFetched)
        #expect(item.ogTitle == "Recovered")
    }
}
