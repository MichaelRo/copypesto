// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("What the keyboard does with a copy made while it is open (ADR 0104)")
struct KeyboardCaptureTests {
    private let text = ["public.utf8-plain-text", "public.html"]
    private let picture = ["com.apple.uikit.image", "public.heic", "public.png", "public.jpeg"]
    private let link = ["public.url", "public.utf8-plain-text"]
    private let remoteMarker = "com.apple.is-remote-clipboard"
    private let xcodeMarker = "com.apple.coredevice.dtpasteboardd.sync"

    private func decide(
        _ mode: KeyboardCaptureMode, keepsRemote: Bool = false, types: [String], change: Int = 5, handled: Int = 4
    )
    -> KeyboardCapture.Action {
        KeyboardCapture.decide(
            settings: KeyboardCaptureSettings(mode: mode, keepsRemoteCopies: keepsRemote),
            types: types, changeCount: change, handledChangeCount: handled
        )
    }

    @Test("off never offers or saves anything")
    func whenOff_thenNothing() {
        for types in [text, picture, link, text + [remoteMarker]] {
            #expect(decide(.off, keepsRemote: true, types: types) == .nothing)
        }
    }

    @Test("the Paste button is offered for a new text, picture or link copy; Automatically saves it")
    func whenANewSupportedCopyArrives_thenTheModeDecides() {
        for types in [text, picture, link] {
            #expect(decide(.button, types: types) == .offer, "\(types)")
            #expect(decide(.automatic, types: types) == .save, "\(types)")
        }
    }

    @Test("a change already handled is handled once, never again")
    func whenTheChangeWasHandled_thenNothing() {
        #expect(decide(.automatic, types: text, change: 7, handled: 7) == .nothing)
        #expect(decide(.button, types: text, change: 7, handled: 7) == .nothing)
    }

    @Test("a copy with any concealed or transient marker is left alone in every mode")
    func whenAMarkerSaysConcealed_thenNothing() {
        for marker in ExclusionRules.concealedTypeMarkers {
            for mode in KeyboardCaptureMode.allCases {
                #expect(decide(mode, keepsRemote: true, types: text + [marker]) == .nothing, "\(marker) \(mode)")
            }
        }
    }

    @Test("a copy of nothing Pesto keeps is left alone")
    func whenNoTypeIsSupported_thenNothing() {
        #expect(decide(.automatic, types: []) == .nothing)
        #expect(decide(.automatic, types: ["com.apple.notes.richtext", "public.data"]) == .nothing)
    }

    @Test("a copy from another device is kept only when the person keeps those, decided from its types alone")
    func whenTheCopyCameFromAnotherDevice_thenTheSettingDecides() {
        for marker in [remoteMarker, xcodeMarker] {
            #expect(decide(.automatic, keepsRemote: false, types: text + [marker]) == .nothing, "\(marker)")
            #expect(decide(.button, keepsRemote: false, types: text + [marker]) == .nothing, "\(marker)")
            #expect(decide(.automatic, keepsRemote: true, types: text + [marker]) == .save, "\(marker)")
            #expect(decide(.button, keepsRemote: true, types: text + [marker]) == .offer, "\(marker)")
        }
        #expect(KeyboardCapture.isFromAnotherDevice(types: text + [xcodeMarker]))
        #expect(!KeyboardCapture.isFromAnotherDevice(types: text))
    }

    @Test("the setting reads Off, Paste Button and Automatically, defaults to the Paste button, and is backed up")
    func whenTheSettingIsRead_thenOnlyKnownModesCount() {
        #expect(Setting.keyboardCapture.defaultValue == KeyboardCaptureMode.button.rawValue)
        #expect(KeyboardCaptureMode(stored: "automatic") == .automatic)
        #expect(KeyboardCaptureMode(stored: "off") == .off)
        #expect(KeyboardCaptureMode(stored: "always") == .button)
        #expect(Setting.allNames.contains(Setting.keyboardCapture.name))
    }

    @Test("a set written before capture carries it off; a set carries capture through every copy of itself")
    func whenTheSetIsDecodedOrCopied_thenCaptureIsKept() throws {
        let old = QuickInsertSet(createdAt: Date(timeIntervalSince1970: 1_800_000_000), entries: [])
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        json.removeValue(forKey: "capture")
        let decoded = try JSONDecoder().decode(QuickInsertSet.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.capture == .off)

        let settings = KeyboardCaptureSettings(mode: .automatic, keepsRemoteCopies: true)
        let set = old.withCapture(settings)
        #expect(try JSONDecoder().decode(QuickInsertSet.self, from: JSONEncoder().encode(set)).capture == settings)
        #expect(set.withExpiresAt(.now).capture == settings)
        #expect(set.attachingAppIcons { _ in nil }.capture == settings)
        #expect(QuickInsertSet.locked().withCapture(settings).capture == settings)
    }

    @Test("the keyboard's capture reaches the set only while the keyboard is on")
    func whenTheKeyboardIsOff_thenTheSetCarriesNoCapture() throws {
        let settings = KeyboardCaptureSettings(mode: .automatic, keepsRemoteCopies: true)
        let on = QuickInsertSelection.Options(returnsAfterInsert: true, keyboardEnabled: true, capture: settings)
        let off = QuickInsertSelection.Options(returnsAfterInsert: true, keyboardEnabled: false, capture: settings)
        let stored = QuickInsertSelection.Options(
            storedCollections: "*", returnsAfterInsert: true, keyboardEnabled: true, capture: settings
        )
        #expect(on.keyboardCapture == settings)
        #expect(stored.keyboardCapture == settings)
        #expect(off.keyboardCapture == .off)

        let context = try ModelContext(ModelContainerSetup.makeInMemory())
        #expect(try QuickInsertSelection.set(in: context, now: now, options: on).capture == settings)
        #expect(try QuickInsertSelection.set(in: context, now: now, options: off).capture == .off)
    }

    // MARK: Shown first while the keyboard is open

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func pinnedSet(locked: Bool = false) -> QuickInsertSet {
        let pinned = QuickInsertEntry(
            id: UUID(), section: .pinned, kind: .text, title: "Address", text: "1 Infinite Loop",
            expandsOnInsert: false,
            date: now.addingTimeInterval(-3600)
        )
        let recent = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "lunch", text: "lunch at noon", expandsOnInsert: false,
            date: now.addingTimeInterval(-60)
        )
        let set = QuickInsertSet(createdAt: now.addingTimeInterval(-60), entries: [pinned, recent])
        return locked ? .locked() : set
    }

    @Test("a saved copy shows first among the recent clips, newest first, after the pinned ones")
    func whenCopiesWereSaved_thenTheyShowFirstAmongRecent() throws {
        let first = KeyboardSavedCopy(text: "first copy", isRemote: false, date: now.addingTimeInterval(-5))
        let second = KeyboardSavedCopy(text: "https://example.com/menu", isRemote: true, date: now)
        let shown = pinnedSet().showing([first, second])
        let all = KeyboardMenu(hasFullAccess: true, now: now) { shown }.entries(for: .all).map(\.text)
        #expect(all == ["1 Infinite Loop", "https://example.com/menu", "first copy", "lunch at noon"])
        let link = try #require(shown.entries.first { $0.text == "https://example.com/menu" })
        #expect(link.kind == .url)
        #expect(link.fromAnotherDevice)
        #expect(link.section == .recent)
        #expect(shown.entries.first { $0.text == "first copy" }?.title == "first copy")
    }

    @Test("a secret, a blank copy, a copy too long for the set and one already there are never added")
    func whenACopyMayNotBeShown_thenItIsLeftOut() {
        let copies = [
            KeyboardSavedCopy(text: "4111 1111 1111 1111", isRemote: false, date: now),
            KeyboardSavedCopy(text: "   \n ", isRemote: false, date: now),
            KeyboardSavedCopy(
                text: String(repeating: "a", count: QuickInsertPolicy.maxEntryBytes + 1), isRemote: false, date: now
            ),
            KeyboardSavedCopy(text: "lunch at noon", isRemote: false, date: now)
        ]
        #expect(pinnedSet().showing(copies).entries.map(\.text) == ["1 Infinite Loop", "lunch at noon"])
    }

    @Test("a locked set shows no saved copy")
    func whenTheSetIsLocked_thenNothingIsShown() {
        let copy = KeyboardSavedCopy(text: "copied while locked", isRemote: false, date: now)
        let shown = pinnedSet(locked: true).showing([copy])
        #expect(shown.entries.isEmpty)
        #expect(KeyboardMenu(hasFullAccess: true, now: now) { shown }.state == .locked)
    }
}
