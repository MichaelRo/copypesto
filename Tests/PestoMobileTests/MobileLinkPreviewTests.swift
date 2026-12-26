// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Testing
import UIKit
@testable import PestoCore
@testable import PestoCoreNetworking
@testable import PestoMobile

@Suite("A link card's preview is fetched once, under the switch, never while locked")
@MainActor
struct MobileLinkPreviewTests {
    private final class Calls {
        var urls: [URL] = []
        var fails = false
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
        calls.fails = true
        let recovered = URLPreviewResult(
            title: "Recovered", ogImageData: Data([1, 2, 3]), faviconData: nil, siteName: "Example"
        )
        library.state.linkPreviewLoader = LinkPreviewLoader(
            fetch: { url in
                calls.urls.append(url)
                if calls.fails { throw URLError(.notConnectedToInternet) }
                return recovered
            },
            isEnabled: { true }, nsfwMode: { .show }
        )
        let item = try await library.add("https://www.example.com/retry")

        _ = await library.state.loadLinkPreview(for: item)
        #expect(!item.linkPreviewFetched)

        calls.fails = false
        _ = await library.state.loadLinkPreview(for: item)
        #expect(calls.urls.count == 2)
        #expect(item.linkPreviewFetched)
        #expect(item.ogTitle == "Recovered")
    }

    @Test("a legacy poisoned link clip recovers once to v2 and updates ClipPreviewView.LoadKey")
    func whenPoisonedV1ClipIsLoaded_thenUpgradesToV2AndUpdatesPreviewKey() async throws {
        let fixture = try await fixture(enabled: true)
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let item = try await fixture.library.add("https://copypesto.net")
        item.linkPreviewFetched = true
        #expect(item.linkPreviewVersion == 0)

        let beforeKey = ClipPreviewView.LoadKey(item: item, allowed: true, linkPreviews: true)
        let stored = await fixture.library.state.loadLinkPreview(for: item)
        let afterKey = ClipPreviewView.LoadKey(item: item, allowed: true, linkPreviews: true)

        #expect(stored)
        #expect(fixture.calls.urls.count == 1)
        #expect(item.ogTitle == "Basil, grown at home")
        #expect(item.linkPreviewVersion == ClipboardItem.currentLinkPreviewVersion)
        #expect(beforeKey != afterKey)
    }

    @Test("CardMediaState waits for scroll settle before hitting disk or network and releases media on disappear")
    func whenScrollCancelledBeforeSettle_thenZeroDiskOrNetworkWorkRuns() async throws {
        let library = try await MobileTestLibrary()
        let item = try await library.add("https://copypesto.net")
        let state = CardMediaState()
        var diskLoads = 0
        var fetches = 0

        let task = Task { @MainActor in
            await state.load(
                item,
                container: nil,
                isShown: false,
                isConcealed: false,
                fetchPreview: { _ in
                    fetches += 1
                    return false
                },
                loadLinkMedia: { _ in
                    diskLoads += 1
                    return (nil, false)
                },
                waitUntilQuiet: {
                    try? await Task.sleep(for: .seconds(5))
                }
            )
        }
        try await Task.sleep(for: .milliseconds(20))
        task.cancel()
        await task.value

        #expect(diskLoads == 0)
        #expect(fetches == 0)

        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { ctx in
            UIColor.green.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let populated = CardMediaState(linkPicture: image)
        #expect(populated.linkPicture != nil)
        populated.releaseMedia()
        #expect(populated.linkPicture == nil)
    }

    @Test("CardMediaState.Key changes when contentHash changes for an in-place URL edit")
    func whenURLClipEditedToSameLengthURL_thenCardMediaKeyChanges() {
        let id = UUID()
        let before = CardMediaState.Key(id: id, isShown: false, byteSize: 21, contentHash: "aaa", linkPreviews: true)
        let after = CardMediaState.Key(id: id, isShown: false, byteSize: 21, contentHash: "bbb", linkPreviews: true)
        #expect(before != after)
    }

    @Test("explicit add (New Note or duplicate paste) bumps explicitAddRevision while tap-to-copy does not")
    func whenExplicitAddRuns_thenExplicitAddRevisionBumpsButCopyDoesNot() async throws {
        let library = try await MobileTestLibrary()
        let initialRev = library.state.explicitAddRevision
        let firstAdded = await library.state.add(ClipCapture.text("https://copypesto.net"))
        #expect(firstAdded)
        let afterFirst = library.state.explicitAddRevision
        #expect(afterFirst > initialRev)

        let first = try #require(library.state.historyStore?.items.first)
        // Simulates tapping a card to copy: must NOT bump explicitAddRevision so GridOrder stays frozen.
        _ = library.state.copy(first)
        #expect(library.state.explicitAddRevision == afterFirst)

        // Simulates New Note with identical text (`keepsSameText: true`): creates a distinct clip and bumps revision.
        let countBefore = library.state.historyStore?.items.count ?? 0
        let added = await library.state.add(
            ClipCapture.text("https://copypesto.net")?.with(captureMethod: .note),
            into: nil,
            keepsSameText: true
        )
        #expect(added)
        #expect(library.state.explicitAddRevision > afterFirst)
        #expect((library.state.historyStore?.items.count ?? 0) == countBefore + 1)
    }
}
