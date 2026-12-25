// SPDX-License-Identifier: MIT
import AppKit
import Testing
@testable import PestoCore

@MainActor
@Suite("Source app icon cache")
struct SourceIconCacheTests {
    @Test("a missing bundle ID has no icon")
    func whenNoBundleID_thenNil() {
        #expect(SourceIconCache().image(forBundleID: nil) == nil)
    }

    @Test("an installed app resolves to an icon")
    func whenInstalledApp_thenImage() {
        #expect(SourceIconCache().image(forBundleID: "com.apple.finder") != nil)
    }

    @Test("an app this Mac cannot find hands out no icon to share, rather than the disk's")
    func whenAppIsUnknown_thenNoPNG() {
        let cache = SourceIconCache()
        #expect(cache.pngData(forBundleID: "net.copypesto.no-such-app-\(UUID().uuidString)") == nil)
        #expect(cache.pngData(forBundleID: "com.apple.finder") != nil)
    }

    @Test("the same bundle ID is resolved once and shared by every card")
    func whenAskedTwice_thenSameInstance() throws {
        let cache = SourceIconCache()
        let first = try #require(cache.image(forBundleID: "com.apple.finder"))
        let second = try #require(cache.image(forBundleID: "com.apple.finder"))
        #expect(first === second)
    }

    #if DEBUG
    @Test("a fixture with no cleared artwork keeps the real name and requests no placeholder")
    func whenFixtureHasNoArtwork_thenTheSourceUsesItsNameOnly() throws {
        let cache = SourceIconCache()
        let notes = try #require(MarketingSeed.sourceApps.first { $0.displayName == "Notes" })
        cache.installFixtureRecords([notes])
        #expect(cache.displayName(forBundleID: notes.bundleID) == "Notes")
        #expect(cache.isNameOnlyFixture(forBundleID: notes.bundleID))
        #expect(!cache.isNameOnlyFixture(forBundleID: "com.apple.finder"))
    }

    @Test("a fixture that draws icons shows the app's own, with the fixture's name and color")
    func whenFixtureDrawsIcons_thenTheAppShowsItsOwn() throws {
        let cache = SourceIconCache()
        let finder = try #require(MarketingSeed.sourceApps.first { $0.displayName == "Finder" })
        cache.installFixtureRecords([finder], drawingIcons: true)
        #expect(cache.image(forBundleID: finder.bundleID) != nil)
        #expect(!cache.isNameOnlyFixture(forBundleID: finder.bundleID))
        #expect(cache.record(for: finder.bundleID).dominantColorHex == finder.dominantColorHex)
    }
    #endif
}
