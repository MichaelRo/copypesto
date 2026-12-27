// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore
@testable import PestoMobile

@Suite("The app keeps the AutoFill set in step with the history")
@MainActor
struct MobileQuickInsertTests {
    private let secret = "ghp_8fK2mQ9xLr4TzW7nB1vC6yH3sJ5dE0aGpU2i"

    private final class Switch {
        var isOn: Bool

        init(_ isOn: Bool) {
            self.isOn = isOn
        }
    }

    @MainActor
    private struct Fixture {
        let target: QuickInsertTarget
        let secrets: MemorySecrets
        let setting: Switch

        var file: QuickInsertFile {
            target.file
        }

        func read() throws -> QuickInsertSet {
            try file.read(with: #require(try target.keys.key()))
        }
    }

    private func fixture(on: Bool) throws -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-mobile-quick-insert-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let secrets = MemorySecrets()
        let setting = Switch(on)
        let target = QuickInsertTarget(
            file: QuickInsertFile(root: root), keys: QuickInsertKeyStore(secrets: secrets), isEnabled: { setting.isOn }
        )
        return Fixture(target: target, secrets: secrets, setting: setting)
    }

    /// The texts of the set once the pending rewrite has run, waiting out saves that start a new one.
    private func written(_ fixture: Fixture) async throws -> [String] {
        let deadline = ContinuousClock.now + .seconds(10)
        while ContinuousClock.now < deadline {
            let texts = try fixture.read().entries.map(\.text)
            if !texts.isEmpty { return texts }
            try await Task.sleep(for: .milliseconds(100))
        }
        return []
    }

    @Test("with the setting off there is no file and the Keychain is never asked")
    func whenOff_thenNoFileAndNoKey() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: false)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        library.state.quickInsert = fixture.target
        try await library.add("a note")

        await library.state.writeQuickInsertAsync()
        library.state.didLeaveForeground()

        #expect(!fixture.file.exists)
        #expect(fixture.secrets.readCount == 0)
    }

    @Test("on, the set is written with the history's text; a secret is not in it")
    func whenOn_thenTheSetIsWritten() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        library.state.quickInsert = fixture.target
        try await library.add("12 Basil Lane")
        try await library.service.ingest(#require(ClipCapture.text(secret)))
        try await library.refreshed()

        await library.state.writeQuickInsertAsync()

        #expect(try fixture.read().entries.map(\.text) == ["12 Basil Lane"])
        let bytes = try Data(contentsOf: fixture.file.url)
        #expect(bytes.range(of: Data("Basil".utf8)) == nil)
    }

    @Test("a change to the history is written after a moment, and leaving the foreground writes at once")
    func whenTheHistoryChanges_thenTheSetFollows() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        library.state.quickInsert = fixture.target
        await library.state.writeQuickInsertAsync()
        #expect(try fixture.read().entries.isEmpty)

        try await library.add("first")
        #expect(try await written(fixture) == ["first"])

        try await library.add("second")
        library.state.didLeaveForeground()
        await library.state.quickInsertWrites?.value
        #expect(try fixture.read().entries.map(\.text) == ["second", "first"])
    }

    @Test("a clip saved while the app is leaving is in the set before iOS may suspend it")
    func whenAClipIsSavedWhileLeaving_thenItIsWrittenBeforeTheTimeIsGivenBack() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        library.state.quickInsert = fixture.target
        let system = FakeSystem()
        library.state.backgroundWork = system.work
        try await library.add("first")
        let (writing, writeBegan) = AsyncStream.makeStream(of: Void.self)
        let (saved, clipSaved) = AsyncStream.makeStream(of: Void.self)
        library.state.quickInsertThumbSync = { _, _, _, _ in
            writeBegan.yield()
            for await _ in saved {
                break
            }
        }

        library.state.didLeaveForeground()
        for await _ in writing {
            break
        }
        try await library.service.ingest(#require(ClipCapture.text("second")))
        library.state.quickInsertHistoryChanged()
        #expect(system.ended.isEmpty)
        library.state.quickInsertThumbSync = nil
        clipSaved.finish()
        for _ in 0..<1000 where system.ended.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(system.ended.count == 1)
        #expect(try fixture.read().entries.map(\.text) == ["second", "first"])
    }

    @Test("Clear History empties the set at once")
    func whenTheHistoryIsCleared_thenTheSetIsEmpty() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        library.state.quickInsert = fixture.target
        try await library.add("to be cleared")
        await library.state.writeQuickInsertAsync()
        #expect(try fixture.read().entries.count == 1)

        await library.state.clearHistory()

        #expect(try fixture.read().entries.isEmpty)
    }

    @Test("a clip edited into a secret leaves the set on the next write")
    func whenAClipBecomesSecret_thenItLeavesTheSet() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        library.state.quickInsert = fixture.target
        let item = try await library.add("harmless")
        await library.state.writeQuickInsertAsync()
        #expect(try fixture.read().entries.map(\.text) == ["harmless"])

        #expect(try await library.service.updateText(id: item.id, text: secret) == .saved)
        try await library.refreshed()
        #expect(try #require(library.store.item(for: item.id)).sensitivityRaw != nil)
        await library.state.writeQuickInsertAsync()

        #expect(try fixture.read().entries.isEmpty)
    }

    @Test("a set that cannot be written again is removed, never left with clips deleted or made secret since")
    func whenARewriteFails_thenTheOldSetIsRemoved() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        library.state.quickInsert = fixture.target
        try await library.add("written while unlocked")
        await library.state.writeQuickInsertAsync()
        #expect(fixture.file.exists)

        fixture.secrets.refusesReads = true
        await library.state.writeQuickInsertAsync()

        #expect(!fixture.file.exists)
    }

    @Test("a deleted clip leaves the set at once, not after the rewrite's pause")
    func whenAClipIsDeleted_thenItLeavesTheSetAtOnce() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        library.state.quickInsert = fixture.target
        let item = try await library.add("delete me")
        await library.state.writeQuickInsertAsync()
        #expect(try fixture.read().entries.map(\.text) == ["delete me"])

        await library.state.delete([item.id])

        #expect(try fixture.read().entries.isEmpty)
    }

    @Test("turning the setting off removes the file and the key")
    func whenTurnedOff_thenTheFileAndKeyGo() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        library.state.quickInsert = fixture.target
        try await library.add("kept for a while")
        await library.state.writeQuickInsertAsync()
        #expect(fixture.file.exists)

        fixture.setting.isOn = false
        library.state.quickInsertSettingChanged()

        #expect(!fixture.file.exists)
        #expect(try fixture.target.keys.key() == nil)
    }

    @Test("the extension's path opens what the app wrote: the same file, the same shared key")
    func whenTheExtensionReads_thenItOpensTheAppsSet() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        library.state.quickInsert = fixture.target
        try await library.add("Dear {{date}},")
        let pinned = try #require(library.store.items.first)
        await library.state.togglePin(pinned.id)
        try await library.refreshed()
        await library.state.writeQuickInsertAsync()

        let reader = QuickInsertKeyStore(secrets: fixture.secrets)
        let set = try QuickInsertFile(root: fixture.file.root).read(with: #require(try reader.key()))
        let menu = QuickInsertMenu(set: set)

        #expect(menu.state == .ready)
        #expect(menu.groups(matching: "").flatMap(\.entries).map(\.section) == [.snippets])
        #expect(menu.groups(matching: "", chip: .snippets).map(\.section) == [.snippets])
        #expect(try !#require(set.entries.first).insertionText().contains("{{"))
    }

    @Test("legacy quickInsertEnabled migrates once to keyboardEnabled and autoFillEnabled")
    func whenLegacyQuickInsertEnabled_thenMigratesToKeyboardAndAutoFill() {
        let defaults = ThrowawayDefaults.make()
        defaults.set(true, for: Setting.quickInsertEnabled)

        MobileAppState.migrateQuickInsertSettingsIfNeeded(defaults: defaults)

        #expect(defaults.value(for: Setting.keyboardEnabled))
        #expect(defaults.value(for: Setting.autoFillEnabled))
        #expect(defaults.value(for: Setting.quickInsertEnabled))

        defaults.set(false, for: Setting.keyboardEnabled)
        defaults.set(false, for: Setting.autoFillEnabled)
        defaults.set(false, for: Setting.quickInsertEnabled)
        MobileAppState.migrateQuickInsertSettingsIfNeeded(defaults: defaults)

        #expect(!defaults.value(for: Setting.keyboardEnabled))
        #expect(!defaults.value(for: Setting.autoFillEnabled))
    }

    @Test("a keyboard size of Medium, saved before Medium was dropped, is rewritten as System so Settings shows it")
    func whenMediumIsStored_thenTheSettingBecomesSystem() {
        let defaults = ThrowawayDefaults.make()
        defaults.set("medium", for: Setting.keyboardSize)
        MobileAppState.migrateKeyboardSizeIfNeeded(defaults: defaults)
        #expect(defaults.value(for: Setting.keyboardSize) == KeyboardSize.system.rawValue)

        defaults.set(KeyboardSize.large.rawValue, for: Setting.keyboardSize)
        MobileAppState.migrateKeyboardSizeIfNeeded(defaults: defaults)
        #expect(defaults.value(for: Setting.keyboardSize) == KeyboardSize.large.rawValue)
    }

    @Test("when only AutoFill is enabled, the set is written for AutoFill while the keyboard menu stays unavailable")
    func whenOnlyAutoFillEnabled_thenKeyboardMenuIsUnavailable() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        var target = fixture.target
        target.options = {
            QuickInsertSelection.Options(keyboardEnabled: false)
        }
        library.state.quickInsert = target
        try await library.add("12 Basil Lane")

        await library.state.writeQuickInsertAsync()

        let set = try fixture.read()
        #expect(set.entries.map(\.text) == ["12 Basil Lane"])
        #expect(!set.keyboardEnabled)
        #expect(KeyboardMenu(hasFullAccess: true) { set }.state == .unavailable)
    }

    @Test("reconcileKeyboardSize updates Setting.keyboardSize and rewrites the quick-insert set")
    func whenKeyboardSizeSavedInGroup_thenAppReconcilesAndRewrites() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        let defaults = ThrowawayDefaults.make()
        var target = fixture.target
        target.options = {
            QuickInsertSelection.Options(
                keyboardSize: KeyboardSize(rawValue: defaults.value(for: Setting.keyboardSize)) ?? .system
            )
        }
        library.state.quickInsert = target

        let store = KeyboardSizeStore(root: fixture.file.root)
        try store.save(.large)

        library.state.reconcileKeyboardSize(defaults: defaults, store: store)
        await library.state.quickInsertWrites?.value

        #expect(defaults.value(for: Setting.keyboardSize) == KeyboardSize.large.rawValue)
        #expect(try fixture.read().keyboardSize == .large)
    }

    @Test("Clear History keeps the user's accent, keyboardSize and keyboard capture in the empty QuickInsertSet")
    func whenCleared_thenQuickInsertRetainsThemeAndSize() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        var target = fixture.target
        let theme = WidgetSnapshot.Theme.resolve(accent: "blue", theme: "parmesan", darkTheme: "")
        let capture = KeyboardCaptureSettings(mode: .automatic, keepsRemoteCopies: true)
        target.options = {
            QuickInsertSelection.Options(keyboardSize: .large, accent: theme, capture: capture)
        }
        library.state.quickInsert = target
        try await library.add("Clear me")
        await library.state.writeQuickInsertAsync()
        let key = try #require(try target.keys.key())
        let saved = try #require(KeyboardAddition.text(
            "saved in the keyboard",
            isRemote: false,
            date: .now,
            inboxFile: "x"
        ))
        try target.additions.write(KeyboardAdditions(items: [saved]), setKey: key)

        await library.state.clearHistory()

        #expect(try target.additions.read(setKey: key).items.isEmpty)

        let cleared = try fixture.read()
        #expect(cleared.entries.isEmpty)
        #expect(cleared.keyboardSize == .large)
        #expect(cleared.accent == theme)
        #expect(cleared.capture == capture)
    }

    @Test("the keyboard's capture setting is written into the set, and only while the keyboard is on")
    func whenCaptureIsChosen_thenTheSetCarriesIt() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        let capture = KeyboardCaptureSettings(mode: .automatic, keepsRemoteCopies: false)
        let keyboard = Switch(true)
        var target = fixture.target
        target.options = {
            QuickInsertSelection.Options(returnsAfterInsert: true, keyboardEnabled: keyboard.isOn, capture: capture)
        }
        library.state.quickInsert = target
        try await library.add("lunch at noon")

        await library.state.writeQuickInsertAsync()
        #expect(try fixture.read().capture == capture)

        keyboard.isOn = false
        await library.state.writeQuickInsertAsync()
        #expect(try fixture.read().capture == .off)
    }

    @Test("turning the keyboard and AutoFill off removes what the keyboard saved, with the set and the key")
    func whenTurnedOff_thenTheKeyboardsAdditionsGo() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        library.state.quickInsert = fixture.target
        try await library.add("lunch at noon")
        await library.state.writeQuickInsertAsync()
        let key = try #require(try fixture.target.keys.key())
        let saved = try #require(KeyboardAddition.text(
            "saved in the keyboard",
            isRemote: false,
            date: .now,
            inboxFile: "x"
        ))
        try fixture.target.additions.write(KeyboardAdditions(items: [saved]), setKey: key)

        fixture.setting.isOn = false
        library.state.quickInsertSettingChanged()

        #expect(!FileManager.default.fileExists(
            atPath: fixture.file.root.appendingPathComponent(AppIdentity.keyboardAdditionsFileName).path
        ))
    }

    @Test("default QuickInsert options read all non-hidden collections and skip hidden ones")
    func whenDefaultAllCollections_thenCarriesNonHiddenInOrder() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        let work = try #require(library.state.addCollection(named: "Work", existing: []))
        let hidden = try #require(library.state.addCollection(named: "Private", existing: [work]))
        try await library.service.ingest(#require(ClipCapture.text("Standup")), collectionID: work.id)
        try await library.service.ingest(#require(ClipCapture.text("Hidden clip")), collectionID: hidden.id)
        try await library.refreshed()

        var target = fixture.target
        target.options = {
            QuickInsertSelection.Options(
                storedCollections: Setting.keyboardCollections.defaultValue,
                hiddenCollectionIDs: [hidden.id],
                returnsAfterInsert: true
            )
        }
        library.state.quickInsert = target
        await library.state.writeQuickInsertAsync()

        let set = try fixture.read()
        #expect(set.collections.map(\.name) == ["Work"])
        #expect(set.entries.contains { $0.text == "Standup" })
        #expect(!set.entries.contains { $0.text == "Hidden clip" && $0.section == .collection })
    }

    @Test("collection-pinned snippets keep expandsOnInsert and remembered field memory for AutoFill")
    func whenCollectionSnippetHasFillIns_thenExpandsOnInsertAndCarriesMemory() async throws {
        let library = try await MobileTestLibrary()
        let fixture = try fixture(on: true)
        defer { try? FileManager.default.removeItem(at: fixture.file.root) }
        let work = try #require(library.state.addCollection(named: "Work", existing: []))
        try await library.service.ingest(#require(ClipCapture.text("Hi {{input:name}}?")), collectionID: work.id)
        try await library.refreshed()
        let snippet = try #require(library.store.items.first)
        await library.state.togglePin(snippet.id)
        try await library.refreshed()
        let context = try #require(library.state.historyContainer?.mainContext)
        snippet.customTitle = "Greeting"
        snippet.updateMetadata { $0.fieldMemory = ["name": "Alex"] }
        try context.saveOrRollback()

        let options = QuickInsertSelection.Options(
            storedCollections: Setting.keyboardCollections.defaultValue,
            returnsAfterInsert: true,
            rememberFillIns: true
        )
        let set = try QuickInsertSelection.set(in: context, now: .now, options: options) {
            PestoMobile.CardFootLine.source(
                PestoMobile.CardFootLine.origin(of: $0),
                device: PestoMobile.CardFootLineView.device
            )
        }
        let entry = try #require(set.entries.first { $0.id == snippet.id })
        #expect(set.collections.first?.entryIDs == [snippet.id])
        #expect(entry.expandsOnInsert)
        #expect(entry.fieldMemory?["name"] == "Alex")
    }
}
