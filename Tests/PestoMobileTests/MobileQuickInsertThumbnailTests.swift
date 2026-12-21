// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore
@testable import PestoMobile

@Suite("The app keeps the keyboard's thumbnails and the set in step with the history")
@MainActor
struct MobileQuickInsertThumbnailTests {
    private final class Switch {
        var isOn: Bool

        init(_ isOn: Bool) {
            self.isOn = isOn
        }
    }

    @MainActor
    private struct Fixture {
        let target: QuickInsertTarget
        let setting: Switch

        func read() throws -> QuickInsertSet {
            try target.file.read(with: #require(try target.keys.key()))
        }
    }

    private func fixture(on: Bool, defaults: UserDefaults? = nil) throws -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-mobile-quick-insert-thumbs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let setting = Switch(on)
        var target = QuickInsertTarget(
            file: QuickInsertFile(root: root), keys: QuickInsertKeyStore(secrets: MemorySecrets()),
            isEnabled: { setting.isOn }
        )
        if let defaults { target.options = { QuickInsertTarget.options(from: defaults) } }
        return Fixture(target: target, setting: setting)
    }

    private func plantThumbnail(in fixture: Fixture) throws {
        let key = try fixture.target.keys.loadOrCreate()
        try fixture.target.thumbs.sync(
            wanted: [QuickInsertThumbStore.Wanted(id: UUID(), revision: "1-aa") { Data(repeating: 1, count: 64) }],
            with: key
        )
        #expect(FileManager.default.fileExists(atPath: fixture.target.thumbs.directory.path))
    }

    @Test("Clear History removes the thumbnail sidecars with the set's pictures")
    func whenTheHistoryIsCleared_thenTheThumbnailsGo() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.target.file.root) }
        library.state.quickInsert = fixture.target
        try await library.add("to be cleared")
        await library.state.writeQuickInsertAsync()
        try plantThumbnail(in: fixture)

        await library.state.clearHistory()

        #expect(!FileManager.default.fileExists(atPath: fixture.target.thumbs.directory.path))
    }

    @Test("the written set carries Pesto's Apple Intelligence switch for the keyboard's Ask (ADR 0022)")
    func whenTheSwitchFlips_thenTheWrittenSetFollows() async throws {
        let library = try await MobileTestLibrary()
        let defaults = ThrowawayDefaults.make()
        let fixture = try fixture(on: true, defaults: defaults)
        defer { try? FileManager.default.removeItem(at: fixture.target.file.root) }
        library.state.quickInsert = fixture.target
        try await library.add("a clip to carry")

        defaults.set(false, for: Setting.appleIntelligenceEnabled)
        await library.state.writeQuickInsertAsync()
        #expect(try !fixture.read().asksWithModel)

        defaults.set(true, for: Setting.appleIntelligenceEnabled)
        await library.state.writeQuickInsertAsync()
        #expect(try fixture.read().asksWithModel)
    }

    @Test("the keyboard's options come only from the preferences they are read from, the theme and locks included")
    func whenOptionsAreRead_thenEveryValueComesFromTheGivenDefaults() {
        let defaults = ThrowawayDefaults.make()
        let locked = UUID()
        defaults.set(LockedCollections.encode([locked]), for: Setting.lockedCollections)
        defaults.set(AppTheme.mortar.rawValue, for: Setting.appTheme)

        let options = QuickInsertTarget.options(from: defaults)

        #expect(options.lockedCollectionIDs == [locked])
        #expect(options.accent == WidgetSnapshot.Theme.current(in: defaults))
        #expect(options.accent != WidgetSnapshot.Theme.current(in: ThrowawayDefaults.make()))
    }

    @Test("emptying the set, which the History Lock does, removes the thumbnail sidecars")
    func whenTheSetIsEmptied_thenTheThumbnailsGo() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.target.file.root) }
        library.state.quickInsert = fixture.target
        await library.state.writeQuickInsertAsync()
        try plantThumbnail(in: fixture)

        library.state.emptyQuickInsert()

        #expect(!FileManager.default.fileExists(atPath: fixture.target.thumbs.directory.path))
    }

    @Test("turning the keyboard and AutoFill off removes the thumbnail sidecars with the key")
    func whenTurnedOff_thenTheThumbnailsGo() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.target.file.root) }
        library.state.quickInsert = fixture.target
        await library.state.writeQuickInsertAsync()
        try plantThumbnail(in: fixture)

        fixture.setting.isOn = false
        library.state.quickInsertSettingChanged()

        #expect(!FileManager.default.fileExists(atPath: fixture.target.thumbs.directory.path))
    }

    @Test("a rewrite that finds no picture left removes sidecars no clip lists")
    func whenARewriteListsNoPicture_thenStaleThumbnailsAreRemoved() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.target.file.root) }
        library.state.quickInsert = fixture.target
        try plantThumbnail(in: fixture)
        try await library.add("text only")

        await library.state.writeQuickInsertAsync()

        #expect(!FileManager.default.fileExists(atPath: fixture.target.thumbs.directory.path))
    }

    @Test("a background sync's clips are in the set before the task is finished, and a failed exchange writes nothing")
    func whenABackgroundSyncEnds_thenTheSetIsRewrittenFirst() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.target.file.root) }
        library.state.quickInsert = fixture.target
        await library.state.writeQuickInsertAsync()
        // Suppress the 1 s foreground debounce while seeding the clip so CI slowness cannot rewrite the set before
        // `refreshQuickInsertAfterBackgroundSync` runs.
        fixture.setting.isOn = false
        try await library.add("pulled in the background")
        fixture.setting.isOn = true
        #expect(try fixture.read().entries.isEmpty)

        await library.state.refreshQuickInsertAfterBackgroundSync(exchanged: false)
        #expect(try fixture.read().entries.isEmpty)

        await library.state.refreshQuickInsertAfterBackgroundSync(exchanged: true)
        #expect(try fixture.read().entries.map(\.text) == ["pulled in the background"])
    }
}
