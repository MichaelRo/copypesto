// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import PestoCore
import SwiftUI
import Testing
@testable import Pesto

@Suite("Native AppKit card context menu builder and anchor")
@MainActor
struct CardContextMenuBuilderTests {
    private func fullActions(
        recognizedText: Bool = false,
        onSaveImageAs: @escaping @MainActor (ClipboardItem) -> Void = { _ in },
        onEditText: @escaping @MainActor (ClipboardItem) -> Void = { _ in }
    )
        -> CardActions
    {
        var actions = CardActions()
        actions.paste = { _ in }
        actions.pasteAs = { _, _ in }
        actions.pasteAsFile = { _ in }
        actions.copy = { _ in }
        actions.copyTransformed = { _, _ in }
        actions.copyAsFile = { _ in }
        actions.copyText = { _, _ in }
        actions.copyRecognizedText = { _ in recognizedText }
        actions.recognizedTextOffered = { _ in recognizedText }
        actions.quickLook = { _ in }
        actions.saveImage = { _ in }
        actions.saveImageAs = onSaveImageAs
        actions.share = { _, _ in }
        actions.entityAction = { _ in }
        actions.aiAction = { _, _ in }
        actions.togglePin = { _ in }
        actions.moveToCollection = { _, _ in }
        actions.newCollection = { _ in }
        actions.setMark = { _, _ in }
        actions.editText = onEditText
        actions.showDetails = { _ in }
        actions.assignHotkey = { _, _ in }
        actions.setExpiry = { _, _ in }
        actions.toggleSensitive = { _ in }
        actions.treatAsSecret = { _ in }
        actions.notASecret = { _ in }
        actions.alwaysCoverApp = { _ in }
        actions.sensitivityPlan = { item in
            ShelfBulk.sensitivityPlan(
                [ShelfBulk.SensitivityCandidate(
                    id: item.id,
                    type: item.type,
                    isNSFW: item.isNSFW,
                    isHiddenSecret: item.sensitivityRaw != nil,
                    isCovered: false,
                    isConcealed: false
                )],
                platform: .mac
            )
        }
        actions.delete = { _ in }
        return actions
    }

    private func buildMenu(
        for item: ClipboardItem,
        actions: CardActions? = nil,
        isPrivacyBlurred: Bool = false,
        accessibleColor: Bool = false,
        unavailableSlots: Set<Int> = [],
        collections: [CollectionRef] = []
    )
    -> NSMenu {
        let card = ClipboardCard(
            item: item,
            unavailableHotkeySlots: unavailableSlots,
            isPrivacyBlurred: isPrivacyBlurred,
            availableCollections: collections
        )
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 180))
        let resolvedActions = actions ?? fullActions()
        return card.buildNativeContextMenu(
            anchorView: host,
            actions: resolvedActions,
            useAccessibleColorSubmenu: accessibleColor
        )
    }

    @Test("text clip menu has HIG titles, valid icons, shortcuts, Option alternates, and Finder color dots")
    func whenTextClipMenuBuilt_thenMatchesNativeHIGSpec() throws {
        let item = ClipboardItem(
            type: .text, previewText: "Hello world", contentHash: "h1", byteSize: 11,
            deviceID: "d", sequenceNumber: 1
        )
        item.pinnedHotkeyIndex = 2
        let menu = buildMenu(for: item, unavailableSlots: [3])

        #expect(!menu.allowsContextMenuPlugIns)
        #expect(!menu.autoenablesItems)

        let titles = menu.items.filter { !$0.isSeparatorItem && !$0.isAlternate }.map(\.title)
        #expect(titles.contains("Paste"))
        #expect(titles.contains("Paste as Plain Text"))
        #expect(titles.contains("Copy"))
        #expect(titles.contains("Paste As"))
        #expect(titles.contains("Copy As"))
        #expect(!titles.contains("Paste As\u{2026}"))
        #expect(!titles.contains("Copy As\u{2026}"))
        #expect(titles.contains("Edit"))
        #expect(!titles.contains("Show Details"))
        #expect(!titles.contains("Show Details\u{2026}"))
        #expect(titles.contains("Add Title"))
        #expect(!titles.contains("Add Title\u{2026}"))
        #expect(titles.contains("Share\u{2026}"))
        #expect(titles.last == "Delete")

        let pasteIndex = try #require(menu.items.firstIndex { $0.title == "Paste" })
        let pasteAlt = menu.items[pasteIndex + 1]
        #expect(pasteAlt.isAlternate)
        #expect(pasteAlt.title == "Paste as File")
        #expect(pasteAlt.keyEquivalent.isEmpty)
        #expect(pasteAlt.keyEquivalentModifierMask == [.option])

        // Verify Option alternates immediately follow their primary rows.
        let copyIndex = try #require(menu.items.firstIndex { $0.title == "Copy" })
        let copyAlt = menu.items[copyIndex + 1]
        #expect(copyAlt.isAlternate)
        #expect(copyAlt.title == "Copy as Plain Text")
        #expect(copyAlt.keyEquivalent == "c")
        #expect(copyAlt.keyEquivalentModifierMask == [.command, .option])

        let detailsIndex = try #require(menu.items.firstIndex { $0.title == "Edit" })
        #expect(menu.items[detailsIndex].keyEquivalent == "i")
        #expect(menu.items[detailsIndex].keyEquivalentModifierMask == [.command])

        // No bare Return key equivalent anywhere.
        for menuItem in menu.items where menuItem.keyEquivalent == "\r" {
            #expect(!menuItem.keyEquivalentModifierMask.isEmpty, "\(menuItem.title) must not bind bare Return")
        }

        // Finder-style inline color dots view is installed by default.
        let colorItem = try #require(menu.items.first { $0.title == "Color" })
        #expect(colorItem.view is MarkDotsMenuItemView)
        #expect(colorItem.submenu == nil)

        // Paste Shortcut uses native state = .on checkmarks (no literal checkmark glyph in title) and valid Remove
        // icon.
        let shortcutSubmenu = try #require(menu.items.first { $0.title == "Paste Shortcut" }?.submenu)
        let slot2 = try #require(shortcutSubmenu.items.first { $0.title == "\u{2303}2" })
        #expect(slot2.state == .on)
        #expect(!slot2.title.contains("\u{2713}"))
        let removeItem = try #require(shortcutSubmenu.items.first { $0.title == "Remove Shortcut" })
        #expect(removeItem.image != nil)
    }

    @Test("accessible color fallback uses a named Color submenu with checkmarks when VoiceOver or DWC is active")
    func whenAccessibleColorRequested_thenUsesNamedSubmenu() throws {
        let item = ClipboardItem(
            type: .text, previewText: "Color me", contentHash: "h2", byteSize: 8,
            deviceID: "d", sequenceNumber: 2
        )
        item.mark = .teal
        let menu = buildMenu(for: item, accessibleColor: true)

        let colorItem = try #require(menu.items.first { $0.title == "Color" })
        #expect(colorItem.view == nil)
        let submenu = try #require(colorItem.submenu)
        let teal = try #require(submenu.items.first { $0.title == "Teal" })
        #expect(teal.state == .on)
        #expect(submenu.items.contains { $0.title == "Remove Color" })
    }

    @Test("image clip without OCR unwraps Paste as File, Copy as File, and Describe Image with zero 1-item submenus")
    func whenImageClipWithoutOCR_thenNoSingleItemSubmenus() throws {
        let item = ClipboardItem(
            type: .image, previewText: "", contentHash: "img1", byteSize: 1200,
            deviceID: "d", sequenceNumber: 3
        )
        let menu = buildMenu(for: item, actions: fullActions(recognizedText: false))

        let visible = menu.items.filter { !$0.isSeparatorItem && !$0.isAlternate }
        #expect(visible.contains { $0.title == "Paste as File" && $0.submenu == nil })
        #expect(visible.contains { $0.title == "Copy as File" && $0.submenu == nil })
        #expect(!visible.contains { $0.title == "Paste As" })
        #expect(!visible.contains { $0.title == "Copy As" })

        let saveIndex = try #require(menu.items.firstIndex { $0.title == "Save Image" })
        let saveAlt = menu.items[saveIndex + 1]
        #expect(saveAlt.isAlternate)
        #expect(saveAlt.title == "Save Image As\u{2026}")
        #expect(saveAlt.keyEquivalent == "s")
        #expect(saveAlt.keyEquivalentModifierMask == [.command, .option])

        // If AI Actions are visible on this machine, Describe Image must be unwrapped (no 1-item submenu).
        #expect(!visible.contains { $0.title.hasPrefix("AI Actions") })
    }

    @Test("single detected entity unwraps directly to top-level instead of a 1-item Open With submenu")
    func whenSingleEntityDetected_thenUnwrappedToTopLevel() {
        let item = ClipboardItem(
            type: .text, previewText: "orders@copypesto.net", contentHash: "ent1", byteSize: 20,
            deviceID: "d", sequenceNumber: 4
        )
        let menu = buildMenu(for: item)
        let visible = menu.items.filter { !$0.isSeparatorItem && !$0.isAlternate }
        #expect(!visible.contains { $0.title == "Open With" })
        #expect(visible.contains { $0.title == "Compose Email" })
    }

    @Test("Share is strictly absent on covered, secret, and pending clips")
    func whenProtectedOrPending_thenNoShareItem() {
        let covered = ClipboardItem(
            type: .text, previewText: "private", contentHash: "p1", byteSize: 7,
            deviceID: "d", sequenceNumber: 5
        )
        let coveredMenu = buildMenu(for: covered, isPrivacyBlurred: true)
        #expect(!coveredMenu.items.contains { $0.title == "Share\u{2026}" })

        let secret = ClipboardItem(
            type: .text, previewText: "•••• 4242", sensitivity: .creditCard, contentHash: "p2", byteSize: 19,
            deviceID: "d", sequenceNumber: 6
        )
        let secretMenu = buildMenu(for: secret)
        #expect(!secretMenu.items.contains { $0.title == "Share\u{2026}" })

        let pending = ClipboardItem(
            type: .image, previewText: "", contentHash: "p3", byteSize: 4000,
            deviceID: "d", sequenceNumber: 7
        )
        pending.analysisPending = true
        let pendingMenu = buildMenu(for: pending)
        #expect(!pendingMenu.items.contains { $0.title == "Share\u{2026}" })
    }

    @Test(
        "editable text clip with blob offers primary Edit (⌘I) with no Option alternate, and populates Paste As lazily"
    )
    func whenEditableTextClipBuilt_thenOffersPrimaryEditAndLazySubmenu() throws {
        let item = ClipboardItem(
            type: .text, previewText: "Editable note", contentHash: "ed1", byteSize: 13,
            deviceID: "d", sequenceNumber: 8
        )
        item.blob = ClipboardBlob(
            encryptedData: Data("Editable note".utf8),
            nonceData: Data(),
            mimeType: "public.utf8-plain-text"
        )
        let menu = buildMenu(for: item)

        let editIndex = try #require(menu.items.firstIndex { $0.title == "Edit" })
        #expect(menu.items[editIndex].keyEquivalent == "i")
        #expect(menu.items[editIndex].keyEquivalentModifierMask == [.command])
        #expect(!menu.items.contains { $0.title == "Show Details" })
        #expect(!menu.items.contains { $0.title == "Edit Text" })
        if menu.items.indices.contains(editIndex + 1) {
            #expect(!menu.items[editIndex + 1].isAlternate)
        }

        // Lazy Paste As submenu starts empty on root build and populates on menuNeedsUpdate.
        let pasteAsSubmenu = try #require(menu.items.first { $0.title == "Paste As" }?.submenu)
        #expect(pasteAsSubmenu.items.isEmpty)
        pasteAsSubmenu.delegate?.menuNeedsUpdate?(pasteAsSubmenu)
        #expect(!pasteAsSubmenu.items.isEmpty)
    }

    @Test("multi-select menu uses section header, ⌘P/⇧⌘P shortcuts, and accessible Color multi-select Remove Color")
    func whenMultiSelectBuilt_thenSectionHeaderShortcutsAndBulkColorWork() throws {
        let first = ClipboardItem(
            type: .text, previewText: "First clip", contentHash: "ms1", byteSize: 10,
            deviceID: "d", sequenceNumber: 9
        )
        let second = ClipboardItem(
            type: .text, previewText: "Second clip", contentHash: "ms2", byteSize: 11,
            deviceID: "d", sequenceNumber: 10
        )
        second.mark = .teal
        var actions = fullActions()
        actions.pasteAll = {}
        actions.pasteOneByOne = {}
        actions.menuTargets = { _ in [first, second] }

        let menu = buildMenu(for: first, actions: actions, accessibleColor: true)
        let header = try #require(menu.items.first)
        #expect(header.isSectionHeader)
        #expect(header.title == "2 clips")

        let pasteAll = try #require(menu.items.first { $0.title == "Paste All" })
        #expect(pasteAll.keyEquivalent == "p")
        #expect(pasteAll.keyEquivalentModifierMask == [.command])

        let pasteOneByOne = try #require(menu.items.first { $0.title == "Paste One by One" })
        #expect(pasteOneByOne.keyEquivalent == "p")
        #expect(pasteOneByOne.keyEquivalentModifierMask == [.command, .shift])

        let colorSubmenu = try #require(menu.items.first { $0.title == "Color" }?.submenu)
        #expect(colorSubmenu.items.contains { $0.title == "Remove Color" })
        let teal = try #require(colorSubmenu.items.first { $0.title == "Teal" })
        #expect(teal.state == .off, "mixed selection marks must not show a single color checked")
    }

    @Test("color clip keeps Paste as File as Option alternate instead of a top-level row")
    func whenColorClipBuilt_thenPasteAsFileIsOptionAlternate() throws {
        let color = ClipboardItem(
            type: .color, previewText: "#529D6E", contentHash: "clr1", byteSize: 7,
            deviceID: "d", sequenceNumber: 11
        )
        let menu = buildMenu(for: color)
        let visible = menu.items.filter { !$0.isSeparatorItem && !$0.isAlternate }
        #expect(!visible.contains { $0.title == "Paste as File" })
        let pasteIndex = try #require(menu.items.firstIndex { $0.title == "Paste" })
        let pasteAlt = menu.items[pasteIndex + 1]
        #expect(pasteAlt.isAlternate && pasteAlt.title == "Paste as File")
    }

    @Test("CardMenuAnchor hit-tests LTR, RTL, scrolled offsets, gaps, lift room, and computes visible centers")
    func whenCardMenuAnchorHitTestsShelf_thenHandlesLTRRTLScrollAndGaps() throws {
        let bounds = NSRect(x: 0, y: 0, width: 600, height: 220)
        let cardSize = CGSize(width: 200, height: 180)
        let ltr0 = CardMenuAnchor.Geometry(bounds: bounds, scrollOffsetX: 0, cardSize: cardSize, isRTL: false)
        let ltrScrolled = CardMenuAnchor.Geometry(bounds: bounds, scrollOffsetX: 208, cardSize: cardSize, isRTL: false)
        let rtl0 = CardMenuAnchor.Geometry(bounds: bounds, scrollOffsetX: 0, cardSize: cardSize, isRTL: true)
        let rtlScrolled = CardMenuAnchor.Geometry(bounds: bounds, scrollOffsetX: 208, cardSize: cardSize, isRTL: true)
        // verticalPad = (220 - 180) / 2 = 20; card 0 at x=[16, 216], gap=(216, 224), card 1 at x=[224, 424]
        #expect(CardMenuAnchor.cardIndex(at: NSPoint(x: 50, y: 110), in: ltr0, itemCount: 5) == 0)
        #expect(CardMenuAnchor.cardIndex(at: NSPoint(x: 220, y: 110), in: ltr0, itemCount: 5) == nil)
        #expect(CardMenuAnchor.cardIndex(at: NSPoint(x: 50, y: 10), in: ltr0, itemCount: 5) == nil)
        #expect(CardMenuAnchor.cardIndex(at: NSPoint(x: 50, y: 110), in: ltrScrolled, itemCount: 5) == 1)
        #expect(CardMenuAnchor.cardIndex(at: NSPoint(x: 550, y: 110), in: rtl0, itemCount: 5) == 0)
        #expect(CardMenuAnchor.cardIndex(at: NSPoint(x: 550, y: 110), in: rtlScrolled, itemCount: 5) == 1)
        let center0 = try #require(CardMenuAnchor.cardCenter(at: 0, in: ltr0))
        #expect(center0 == NSPoint(x: 116, y: 110))
        #expect(CardMenuAnchor.cardCenter(at: 10, in: ltr0) == nil)
    }
}
