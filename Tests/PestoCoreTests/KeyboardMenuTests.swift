// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("The keyboard's menu")
struct KeyboardMenuTests {
    private let work = UUID()

    private func entry(_ text: String, _ section: QuickInsertEntry.Section, title: String? = nil) -> QuickInsertEntry {
        QuickInsertEntry(
            id: UUID(), section: section, kind: .text, title: title ?? text, text: text,
            expandsOnInsert: section == .snippets
        )
    }

    private func full() -> QuickInsertSet {
        let standup = entry("Standup at 10", .collection)
        let home = entry("12 Basil Lane", .pinned, title: "Home address")
        return QuickInsertSet(
            createdAt: .now,
            entries: [
                home, entry("Thanks, {{date}}", .snippets), entry("Basil pesto recipe", .recent),
                entry("tracking 1Z999", .recent), standup
            ],
            collections: [
                QuickInsertCollection(id: work, name: "Work", symbolName: "briefcase", entryIDs: [standup.id, home.id])
            ],
            returnsAfterInsert: false
        )
    }

    @Test("the keyboard offers fill-ins but excludes snippets that need system context")
    func whenSnippetsHaveFields_thenKeyboardOffersOnlyLocalInputs() {
        let fill = entry("Hello {{input:Name}}", .snippets)
        let menu = KeyboardMenu(hasFullAccess: true) {
            QuickInsertSet(createdAt: .now, entries: [fill, entry("{{clipboard}}", .snippets)])
        }
        #expect(menu.entries(for: .snippets) == [fill])
    }

    @Test("keyboard expansion fills the input and returns a grapheme offset after the caret")
    func whenTheSnippetPlacesACaret_thenTheOffsetCountsGraphemes() {
        let snippet = entry("{{input:Name}}{{cursor}}👩🏽‍💻e\u{301}", .snippets)
        let expansion = snippet.insertionWithCaret(fills: SnippetFills(values: ["Name": "Basil"]))
        #expect(expansion.text == "Basil👩🏽‍💻e\u{301}")
        #expect(expansion.charactersAfterCursor == 2)
    }

    @Test("an explicit date order expands in the keyboard as it does in the app")
    func whenTheDateHasAnExplicitOrder_thenItIgnoresTheLocaleOrder() throws {
        let snippet = entry("{{date:dmy}} | {{date:mdy}}", .snippets)
        let date = Date(timeIntervalSince1970: 1_774_982_400)
        let expanded = snippet.insertionWithCaret(at: date).text
        #expect(TemplateExpander.fillsWithoutAsking(snippet.text))
        let parts = expanded.components(separatedBy: " | ")
        let dayFirst = try #require(parts.first?.components(separatedBy: "/"))
        let monthFirst = try #require(parts.last?.components(separatedBy: "/"))
        try #require(dayFirst.count == 3 && monthFirst.count == 3)
        #expect(dayFirst[0] == monthFirst[1])
        #expect(dayFirst[1] == monthFirst[0])
        #expect(dayFirst[2] == monthFirst[2])
        #expect(dayFirst[0] != dayFirst[1])
    }

    @Test("without Full Access the menu is restricted and never asks for the set")
    func whenNoFullAccess_thenRestrictedWithoutReading() {
        var reads = 0
        let menu = KeyboardMenu(hasFullAccess: false) {
            reads += 1
            return full()
        }
        #expect(menu.state == .restricted)
        #expect(reads == 0)
        #expect(menu.chips.isEmpty)
    }

    @Test("with Full Access: no set is unavailable, an empty set is empty, otherwise ready")
    func whenFullAccess_thenTheStateSaysWhatThereIs() {
        #expect(KeyboardMenu(hasFullAccess: true) { nil }.state == .unavailable)
        #expect(KeyboardMenu(hasFullAccess: true) { .locked() }.state == .locked)
        #expect(KeyboardMenu(hasFullAccess: true) { .empty }.state == .empty)
        #expect(KeyboardMenu(hasFullAccess: true) { full() }.state == .ready)
    }

    @Test("the chips are All, Pinned and Snippets when they have clips, then the chosen collections")
    func whenReady_thenTheChipsFollowTheShelf() {
        let menu = KeyboardMenu(hasFullAccess: true) { full() }
        #expect(menu.chips.map(\.title) == ["All", "Pinned", "Snippets", "Work"])
        #expect(menu.entries(for: .all).map(\.text) == [
            "12 Basil Lane", "Thanks, {{date}}", "Basil pesto recipe", "tracking 1Z999", "Standup at 10"
        ])
        #expect(menu.entries(for: .collection(work)).map(\.text) == ["Standup at 10", "12 Basil Lane"])
        #expect(menu.returnsAfterInsert == false)
    }

    @Test("All lists every clip newest first, a pinned clip or a snippet among them by when it was last used")
    func whenAllIsShown_thenNewestFirstWhateverTheSection() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func dated(_ text: String, _ section: QuickInsertEntry.Section, minutesAgo: Double) -> QuickInsertEntry {
            QuickInsertEntry(
                id: UUID(), section: section, kind: .text, title: text, text: text,
                expandsOnInsert: section == .snippets, date: now.addingTimeInterval(-minutesAgo * 60)
            )
        }
        let set = QuickInsertSet(createdAt: now, entries: [
            dated("pinned long ago", .pinned, minutesAgo: 600), dated("snippet", .snippets, minutesAgo: 300),
            dated("earlier", .recent, minutesAgo: 60), dated("just copied", .recent, minutesAgo: 1)
        ])
        #expect(KeyboardMenu(hasFullAccess: true) { set }.entries(for: .all).map(\.text) == [
            "just copied", "earlier", "snippet", "pinned long ago"
        ])
    }

    @Test("a search looks through every clip once, a title starting with the word first")
    func whenSearched_thenPrefixMatchesLead() {
        let menu = KeyboardMenu(hasFullAccess: true) { full() }
        #expect(menu.entries(matching: "home").map(\.text) == ["12 Basil Lane"])
        #expect(menu.entries(matching: "BASIL").map(\.text) == ["Basil pesto recipe", "12 Basil Lane"])
        #expect(menu.entries(matching: "zzq").isEmpty)
    }

    @Test("a chosen collection with no clip to offer gets no chip")
    func whenACollectionIsEmpty_thenItHasNoChip() {
        let set = QuickInsertSet(
            createdAt: .now, entries: [entry("Basil pesto recipe", .recent)],
            collections: [QuickInsertCollection(id: UUID(), name: "Empty", symbolName: "folder", entryIDs: [])]
        )
        #expect(KeyboardMenu(hasFullAccess: true) { set }.chips.map(\.title) == ["All"])
    }

    @Test("Hebrew search ignores niqqud and matches final and non-final letters interchangeably")
    func whenHebrewSearched_thenNiqqudAndFinalsMatch() {
        let set = QuickInsertSet(
            createdAt: .now,
            entries: [
                entry("שָׁלוֹם עוֹלָם", .recent),
                entry("מכתב רשמי", .pinned, title: "מכתבים")
            ]
        )
        let menu = KeyboardMenu(hasFullAccess: true) { set }
        #expect(menu.entries(matching: "שלומ").map(\.text) == ["שָׁלוֹם עוֹלָם"])
        #expect(menu.entries(matching: "שלום").map(\.text) == ["שָׁלוֹם עוֹלָם"])
        #expect(menu.entries(matching: "מכתבימ").map(\.text) == ["מכתב רשמי"])
    }

    @Test("when keyboardEnabled is false in the set, the menu is unavailable with no chips or entries")
    func whenKeyboardDisabled_thenUnavailable() {
        let base = full()
        let disabled = QuickInsertSet(
            createdAt: base.createdAt,
            entries: base.entries,
            collections: base.collections,
            returnsAfterInsert: base.returnsAfterInsert,
            keyboardEnabled: false
        )
        let menu = KeyboardMenu(hasFullAccess: true) { disabled }
        #expect(menu.state == .unavailable)
        #expect(menu.chips.isEmpty)
        #expect(menu.entries(for: .all).isEmpty)
        #expect(menu.entries(matching: "Basil").isEmpty)
    }

    @Test("duplicate entry IDs in a set are deduplicated in chips and search matches")
    func whenSetHasDuplicateEntryIDs_thenMatchesAndChipsReturnEachClipOnce() {
        let shared = entry("Basil pesto recipe", .collection, title: "Basil recipe")
        let duplicate = QuickInsertEntry(
            id: shared.id, section: .collection, kind: .text, title: shared.title, text: shared.text,
            expandsOnInsert: false
        )
        let secondCollection = UUID()
        let set = QuickInsertSet(
            createdAt: .now,
            entries: [shared, duplicate],
            collections: [
                QuickInsertCollection(id: work, name: "Work", symbolName: "briefcase", entryIDs: [shared.id]),
                QuickInsertCollection(
                    id: secondCollection, name: "Cooking", symbolName: "fork.knife", entryIDs: [shared.id, shared.id]
                )
            ]
        )
        let menu = KeyboardMenu(hasFullAccess: true) { set }
        #expect(menu.entries(matching: "Basil").map(\.id) == [shared.id])
        #expect(menu.entries(for: .collection(secondCollection)).map(\.id) == [shared.id])
    }
}
