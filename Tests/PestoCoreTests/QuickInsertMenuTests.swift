// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("The AutoFill picker's list")
struct QuickInsertMenuTests {
    private func entry(_ text: String, _ section: QuickInsertEntry.Section, title: String? = nil) -> QuickInsertEntry {
        QuickInsertEntry(
            id: UUID(), section: section, kind: .text, title: title ?? text, text: text,
            expandsOnInsert: section == .snippets
        )
    }

    private var set: QuickInsertSet {
        QuickInsertSet(createdAt: .now, entries: [
            entry("12 Basil Lane", .pinned, title: "Home"),
            entry("Thanks, {{date}}", .snippets),
            entry("Basil pesto recipe", .recent),
            entry("tracking 1Z999", .recent)
        ])
    }

    @Test("no set, or one that would not open, is unavailable; an empty set is empty; otherwise ready")
    func whenLoaded_thenTheStateSaysWhatThereIs() {
        #expect(QuickInsertMenu(set: nil).state == .unavailable)
        #expect(QuickInsertMenu(set: .locked()).state == .locked)
        let expiring = QuickInsertSet(
            createdAt: Date(timeIntervalSince1970: 900),
            entries: set.entries,
            expiresAt: Date(timeIntervalSince1970: 1000)
        )
        #expect(QuickInsertMenu(set: expiring, now: Date(timeIntervalSince1970: 899)).state == .locked)
        #expect(QuickInsertMenu(set: expiring, now: Date(timeIntervalSince1970: 999)).state == .ready)
        #expect(QuickInsertMenu(set: expiring, now: Date(timeIntervalSince1970: 1000)).state == .locked)
        #expect(QuickInsertMenu(set: .empty).state == .empty)
        #expect(QuickInsertMenu(set: set).state == .ready)
    }

    @Test("All returns one flat group sorted newest-first across pinned, snippets, and recent")
    func whenGrouped_thenSectionsAreInOrder() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let oldPinned = QuickInsertEntry(
            id: UUID(), section: .pinned, kind: .text, title: "Home", text: "12 Basil Lane",
            expandsOnInsert: false, date: base.addingTimeInterval(-3600)
        )
        let oldSnippet = QuickInsertEntry(
            id: UUID(), section: .snippets, kind: .text, title: "Thanks", text: "Thanks, {{date}}",
            expandsOnInsert: true, date: base.addingTimeInterval(-1800)
        )
        let newestRecent = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "Newest", text: "Basil pesto recipe",
            expandsOnInsert: false, date: base
        )
        let olderRecent = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "Older", text: "tracking 1Z999",
            expandsOnInsert: false, date: base.addingTimeInterval(-7200)
        )
        let datedSet = QuickInsertSet(createdAt: base, entries: [oldPinned, oldSnippet, newestRecent, olderRecent])
        let menu = QuickInsertMenu(set: datedSet)

        #expect(menu.groups(matching: "").map(\.entries.count) == [4])
        #expect(menu.groups(matching: "").first?.entries.map(\.id) == [
            newestRecent.id,
            oldSnippet.id,
            oldPinned.id,
            olderRecent.id
        ])
        let noSnippets = QuickInsertSet(createdAt: base, entries: [oldPinned, newestRecent, olderRecent])
        #expect(QuickInsertMenu(set: noSnippets).groups(matching: "").first?.entries.map(\.id) == [
            newestRecent.id,
            oldPinned.id,
            olderRecent.id
        ])
    }

    @Test("a search matches the title or the text, ignoring case and accents, and returns a flat All group")
    func whenSearched_thenOnlyMatchesRemain() {
        let menu = QuickInsertMenu(set: set)

        #expect(menu.groups(matching: "basil").flatMap(\.entries).map(\.section) == [.pinned, .recent])
        #expect(menu.groups(matching: "  HOME ").flatMap(\.entries).map(\.text) == ["12 Basil Lane"])
        #expect(menu.groups(matching: "pésto").flatMap(\.entries).map(\.text) == ["Basil pesto recipe"])
        #expect(menu.groups(matching: "nothing like this").isEmpty)
    }

    @Test("a snippet inserts with its fills expanded and its caret marker gone; any other clip as it is")
    func whenInserted_thenSnippetsExpand() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let snippet = entry("Due {{isodate}}{{cursor}}.", .snippets)
        let plain = entry("Due {{isodate}}", .recent)

        let expanded = snippet.insertionText(at: date)
        #expect(!expanded.contains("{{"))
        #expect(expanded.hasPrefix("Due 20"))
        #expect(expanded.hasSuffix("."))
        #expect(plain.insertionText(at: date) == "Due {{isodate}}")
    }

    @Test("when autoFillEnabled is false in the set, the menu is unavailable with no groups")
    func whenAutoFillDisabled_thenUnavailable() {
        let disabled = QuickInsertSet(
            createdAt: .now,
            entries: [entry("12 Basil Lane", .pinned, title: "Home")],
            autoFillEnabled: false
        )
        let menu = QuickInsertMenu(set: disabled)
        #expect(menu.state == .unavailable)
        #expect(menu.groups(matching: "").isEmpty)
    }

    @Test("legacy QuickInsertSet JSON without keyboardEnabled or autoFillEnabled decodes both as true")
    func whenLegacyQuickInsertSetDecoded_thenFlagsDefaultToTrue() throws {
        let legacyJSON = """
        {
            "createdAt": 1800000000,
            "entries": []
        }
        """
        let decoded = try JSONDecoder().decode(QuickInsertSet.self, from: Data(legacyJSON.utf8))
        #expect(decoded.keyboardEnabled)
        #expect(decoded.autoFillEnabled)
    }

    @Test("Setting keys for keyboard, autoFill, and widgets have expected defaults and are registered")
    func whenSettingsChecked_thenDefaultsAndAllNamesMatch() {
        #expect(Setting.keyboardEnabled.defaultValue == true)
        #expect(Setting.autoFillEnabled.defaultValue == true)
        #expect(Setting.widgetsEnabled.defaultValue == true)
        #expect(Setting.allNames.contains(Setting.keyboardEnabled.name))
        #expect(Setting.allNames.contains(Setting.autoFillEnabled.name))
        #expect(Setting.allNames.contains(Setting.widgetsEnabled.name))
    }

    @Test("QuickInsertSelection.Options carries keyboardEnabled and autoFillEnabled")
    func whenOptionsConstructed_thenFlagsArePreserved() {
        let defaults = QuickInsertSelection.Options()
        #expect(defaults.keyboardEnabled)
        #expect(defaults.autoFillEnabled)

        let custom = QuickInsertSelection.Options(
            storedCollections: "",
            returnsAfterInsert: true,
            keyboardEnabled: false,
            autoFillEnabled: false
        )
        #expect(!custom.keyboardEnabled)
        #expect(!custom.autoFillEnabled)
    }

    @Test("QuickInsertMenu builds filter chips and filters groups by chip")
    func whenFilteredByChip_thenOnlyMatchingGroupReturns() {
        let menu = QuickInsertMenu(set: set)
        #expect(menu.chips.map(\.chip) == [.all, .pinned, .snippets])
        #expect(menu.groups(matching: "", chip: .pinned).map(\.section) == [.pinned])
        #expect(menu.groups(matching: "", chip: .snippets).map(\.section) == [.snippets])
        #expect(menu.groups(matching: "", chip: .all).flatMap(\.entries).map(\.section) == [
            .pinned,
            .snippets,
            .recent,
            .recent
        ])
    }

    @Test("interactive fill-in snippets are available in AutoFill and the keyboard")
    func whenFillInSnippetPresent_thenBothPickersOfferIt() {
        #expect(TemplateExpander.fillsWithoutSystemContext("Hi {{name}}, {{date}}"))
        #expect(!TemplateExpander.fillsWithoutSystemContext("Paste: {{clipboard}}"))
        #expect(!TemplateExpander.fillsWithoutSystemContext("App: {{app}}"))

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let fillIn = QuickInsertEntry(
            id: UUID(), section: .snippets, kind: .text, title: "Greeting", text: "Hi {{name}}",
            expandsOnInsert: true, date: now, source: nil, sourceIsThisDevice: true
        )
        let plain = QuickInsertEntry(
            id: UUID(), section: .snippets, kind: .text, title: "Today", text: "On {{date}}",
            expandsOnInsert: true, date: now, source: nil, sourceIsThisDevice: true
        )
        let combined = QuickInsertSet(createdAt: now, entries: [fillIn, plain])
        let autoFill = QuickInsertMenu(set: combined)
        let keyboard = KeyboardMenu(hasFullAccess: true) { combined }
        #expect(autoFill.groups(matching: "").first?.entries.map(\.id) == [fillIn.id, plain.id])
        #expect(keyboard.entries(for: .snippets).map(\.id) == [fillIn.id, plain.id])
    }

    @Test("QuickInsertEntry carries optional fieldMemory backward-compatibly")
    func whenFieldMemoryEncodedOrAbsent_thenDecodesCleanly() throws {
        let withMemory = QuickInsertEntry(
            id: UUID(), section: .snippets, kind: .text, title: "Greeting", text: "Hi {{Name}}",
            expandsOnInsert: true, fieldMemory: ["Name": "Alex"]
        )
        let encoded = try JSONEncoder().encode(withMemory)
        let decoded = try JSONDecoder().decode(QuickInsertEntry.self, from: encoded)
        #expect(decoded.fieldMemory == ["Name": "Alex"])

        let legacyJSON = """
        {
            "id": "\(UUID().uuidString)",
            "section": "snippets",
            "kind": "text",
            "title": "Greeting",
            "text": "Hi {{Name}}",
            "expandsOnInsert": true
        }
        """
        let legacyDecoded = try JSONDecoder().decode(QuickInsertEntry.self, from: Data(legacyJSON.utf8))
        #expect(legacyDecoded.fieldMemory == nil)
    }
}
