// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import PestoCore
import SwiftData
import Testing
@testable import Pesto

@Suite("PR 3 macOS keyboard, multi-select across search, overlay, and accessibility fixes")
@MainActor
struct MacPR3KeyboardAndOverlayTests {
    private static func makeWindow() -> NSWindow {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        win.contentView = NSView(frame: win.contentLayoutRect)
        return win
    }

    private static func keyEvent(
        keyCode: UInt16,
        characters: String = "",
        modifiers: NSEvent.ModifierFlags = [],
        in window: NSWindow
    ) throws
    -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        ))
    }

    // MARK: - M2: Zero dropped first keystroke after ⌘F

    @Test("SearchFieldCaret syncs pre-typed characters into a freshly mounted empty NSTextView without overwriting")
    func whenFieldEditorMountsEmptyWithPreTypedQuery_thenSettleSyncsTextAndPlacesCaretAtEnd() throws {
        let win = Self.makeWindow()
        let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        win.contentView?.addSubview(editor)
        #expect(win.makeFirstResponder(editor))

        let coordinator = KeyNavCoordinator()
        coordinator.isOverlayVisible = true
        coordinator.isSearchActive = true
        coordinator.hostWindow = win
        var query = "I"
        coordinator.searchText = { query }
        coordinator.onCharacterTyped = { query.append($0) }

        // Simulate M2 race: `I` arrived before field mounted, arming caret; now editor mounts empty and `M` arrives.
        SearchFieldCaret.arm()
        #expect(editor.string.isEmpty)
        let event = try Self.keyEvent(keyCode: 46, characters: "M", in: win)
        let returned = coordinator.handle(event)
        #expect(returned === event)
        #expect(editor.string == "I")
        #expect(editor.selectedRange() == NSRange(location: 1, length: 0))

        // Once disarmed, a delayed placeAtEnd() must NOT yank the caret back to the end after the user moved it.
        editor.string = "IMPATIENT"
        editor.setSelectedRange(NSRange(location: 2, length: 0))
        SearchFieldCaret.placeAtEnd(expectedText: "IMPATIENT")
        #expect(editor.selectedRange() == NSRange(location: 2, length: 0))
    }

    // MARK: - M6: Empty-search ⌘A is a safe no-op & dual-window search host isolation

    @Test("Cmd+A in an empty search field is a safe no-op and never selects all history clips")
    func whenCmdAPressedInEmptySearchField_thenOnSelectAllDoesNotFire() throws {
        let win = Self.makeWindow()
        let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        editor.string = ""
        win.contentView?.addSubview(editor)
        #expect(win.makeFirstResponder(editor))

        let coordinator = KeyNavCoordinator()
        coordinator.isOverlayVisible = true
        coordinator.isSearchActive = true
        coordinator.hostWindow = win
        coordinator.searchTextIsEmpty = { editor.string.isEmpty }
        var selectAllCount = 0
        coordinator.onSelectAll = { selectAllCount += 1 }

        let cmdA = try Self.keyEvent(keyCode: 0, characters: "a", modifiers: .command, in: win)
        #expect(coordinator.handle(cmdA) == nil)
        #expect(selectAllCount == 0)

        // With text present, press 1 selects the text and press 2 selects all matching clips.
        editor.string = "pesto"
        editor.setSelectedRange(NSRange(location: 5, length: 0))
        #expect(coordinator.handle(cmdA) == nil)
        #expect(editor.selectedRange() == NSRange(location: 0, length: 5))
        #expect(selectAllCount == 0)

        #expect(coordinator.handle(cmdA) == nil)
        #expect(selectAllCount == 1)
    }

    @Test("Activating search in the Shelf does not activate search in the Floating Window")
    func whenSearchActivatedForShelf_thenPinnedWindowSearchRemainsInactive() {
        let state = AppState()
        state.activateSearch(for: .shelf)
        #expect(state.isSearchActive(for: .shelf))
        #expect(!state.isSearchActive(for: .pinnedWindow))

        state.activateSearch(for: .pinnedWindow)
        #expect(!state.isSearchActive(for: .shelf))
        #expect(state.isSearchActive(for: .pinnedWindow))

        state.isSearchActive = false
        #expect(!state.isSearchActive(for: .shelf))
        #expect(!state.isSearchActive(for: .pinnedWindow))
    }

    // MARK: - MS-2: ⌥Space & ⌥Return multi-select in search + ⌘K Select/Deselect + UX-7 Paste badge

    @Test("Option+Space and Option+Return toggle focused result selection while searching without leaking plain Space")
    func whenOptionSpaceOrOptionReturnInSearch_thenSelectionTogglesAndPlainSpacePassesThrough() throws {
        let win = Self.makeWindow()
        let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        editor.string = "pesto"
        win.contentView?.addSubview(editor)
        #expect(win.makeFirstResponder(editor))

        let coordinator = KeyNavCoordinator()
        coordinator.isOverlayVisible = true
        coordinator.isSearchActive = true
        coordinator.hostWindow = win
        var toggles = 0
        coordinator.onOptionReturnFromSearch = { toggles += 1 }

        // ⌥Space (physical keyCode 49, Option only) toggles selection and consumes event.
        let optSpace = try Self.keyEvent(keyCode: 49, characters: "\u{00A0}", modifiers: .option, in: win)
        #expect(coordinator.handle(optSpace) == nil)
        #expect(toggles == 1)

        // ⌥Return also toggles selection and consumes event.
        let optReturn = try Self.keyEvent(keyCode: 36, characters: "\r", modifiers: .option, in: win)
        #expect(coordinator.handle(optReturn) == nil)
        #expect(toggles == 2)

        // Plain Space still reaches the search field so multi-word queries work.
        let plainSpace = try Self.keyEvent(keyCode: 49, characters: " ", modifiers: [], in: win)
        #expect(coordinator.handle(plainSpace) === plainSpace)
        #expect(toggles == 2)

        // ⌘Space / ⌃Space do NOT toggle selection.
        let ctrlSpace = try Self.keyEvent(keyCode: 49, characters: " ", modifiers: .control, in: win)
        #expect(coordinator.handle(ctrlSpace) === ctrlSpace)
        #expect(toggles == 2)
    }

    @Test("CardMenuModel offers Select/Deselect on Mac only when offersSelect is set, and Paste carries ↩ badge")
    func whenBuildingMacCardMenu_thenSelectClipsAppearsWhenOfferedAndPasteShowsReturnBadge() {
        var resting = CardMenuFacts(platform: .mac, type: .text)
        resting.canEditText = true
        #expect(!CardMenuModel.layout(for: resting).all.contains(.selectClips))

        var searching = resting
        searching.offersSelect = true
        #expect(CardMenuModel.layout(for: searching).all.contains(.selectClips))

        var multiSelected = searching
        multiSelected.selectionCount = 2
        multiSelected.selectionIsText = true
        #expect(CardMenuModel.layout(for: multiSelected).all.contains(.selectClips))

        let item = ClipboardItem(
            type: .text, previewText: "hello", contentHash: "menu-1", byteSize: 5, deviceID: "m", sequenceNumber: 1
        )
        var actions = CardActions()
        actions.paste = { _ in }
        actions.copy = { _ in }
        actions.toggleSelection = { _ in }
        actions.offersSelect = { _ in true }

        let card = ClipboardCard(item: item, isSelected: false, hasSelection: true)
        let menu = card.buildNativeContextMenu(anchorView: NSView(), actions: actions)
        let pasteItem = menu.items.first { $0.title == "Paste" }
        #expect(pasteItem != nil)
        #expect(pasteItem?.keyEquivalent.isEmpty == true)
        #expect(pasteItem?.badge?.stringValue == "\u{21A9}")
        #expect(menu.items.contains { $0.title == "Select" })

        let selectedCard = ClipboardCard(item: item, isSelected: true, hasSelection: true)
        let selectedMenu = selectedCard.buildNativeContextMenu(anchorView: NSView(), actions: actions)
        #expect(selectedMenu.items.contains { $0.title == "Deselect" })
    }

    // MARK: - M13.2: AX label omits trailing ": " for untitled image with empty preview

    @Test("CardAccessibility omits trailing colon and space when an image has no OCR or preview text")
    func whenImageHasEmptyPreview_thenAccessibilityLabelHasNoTrailingColon() {
        let image = CardAccessibility(
            type: .image, sourceName: "Finder", preview: "",
            isHiddenSensitive: false, isPinned: false, hotkeySlot: nil, burnsAfterPaste: false,
            expiresAt: nil, tags: [], collectionName: nil, isRemote: false, age: 10, isSelected: false
        )
        #expect(image.label == "image from Finder")

        let noSource = CardAccessibility(
            type: .image, sourceName: nil, preview: "   ",
            isHiddenSensitive: false, isPinned: false, hotkeySlot: nil, burnsAfterPaste: false,
            expiresAt: nil, tags: [], collectionName: nil, isRemote: false, age: 10, isSelected: false
        )
        #expect(noSource.label == "image")
    }

    @Test("SearchFieldCaret syncs a partial prefix and respects disarm")
    func whenEditorHasPartialPrefixOrIsDisarmed_thenCaretBehavesSafely() {
        let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        editor.string = "I"
        SearchFieldCaret.arm()
        SearchFieldCaret.settle(editor, expectedText: "IM")
        #expect(editor.string == "IM")
        #expect(editor.selectedRange() == NSRange(location: 2, length: 0))

        editor.string = "A"
        editor.setSelectedRange(NSRange(location: 0, length: 1))
        SearchFieldCaret.arm()
        SearchFieldCaret.disarm()
        SearchFieldCaret.settle(editor, expectedText: "AB")
        #expect(editor.string == "A")
        #expect(editor.selectedRange() == NSRange(location: 0, length: 1))
    }

    @Test("Switching active search between Shelf and Floating Window clears stale query and filters (M6)")
    func whenActivatingSearchInOtherHost_thenPreviousHostQueryAndFiltersClear() {
        let state = AppState()
        state.activateSearch(for: .shelf)
        state.searchText = "invoice"
        state.searchTypeFilter = [ClipboardType.url.rawValue]
        state.searchDateFilter = .today
        state.filterChipCursor = 1

        state.activateSearch(for: .pinnedWindow)

        #expect(state.isSearchActive(for: .pinnedWindow))
        #expect(!state.isSearchActive(for: .shelf))
        #expect(state.searchText.isEmpty)
        #expect(state.searchTypeFilter.isEmpty)
        #expect(state.searchDateFilter == .all)
        #expect(state.filterChipCursor == nil)

        state.searchTypeFilter = [ClipboardType.code.rawValue]
        state.typeIntoSearch("q", host: .shelf)
        #expect(state.isSearchActive(for: .shelf))
        #expect(state.searchText == "q")
        #expect(state.searchTypeFilter.isEmpty)

        // Closing the Floating Window clears its search; History Lock clears active search and sensitive filters.
        state.activateSearch(for: .pinnedWindow)
        state.searchText = "secret"
        state.searchSensitiveOnly = true
        state.noResultsAdvice = NoResultsAdvice.make(query: "secret")
        state.pinnedWindowDidHide()
        #expect(!state.isSearchActive)
        #expect(state.searchText.isEmpty)
        #expect(!state.searchSensitiveOnly)
        #expect(state.noResultsAdvice == nil)
    }

    @Test("Backspace during M2 pre-focus search window drops last char instead of appending ASCII DEL (0x7F)")
    func whenBackspacePressedBeforeSearchFieldFocuses_thenDropsLastCharWithoutDEL() throws {
        var typed = "ab"
        let nav = KeyNavCoordinator()
        nav.isOverlayVisible = true
        nav.isSearchActive = true
        nav.onCharacterTyped = { typed += $0 }
        nav.onBackspaceInSearch = { if !typed.isEmpty { typed.removeLast() } }

        let win = Self.makeWindow()
        nav.hostWindow = win
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: win.windowNumber, context: nil,
            characters: "\u{7F}", charactersIgnoringModifiers: "\u{7F}", isARepeat: false, keyCode: 51
        ))
        let result = nav.handle(event)
        #expect(result == nil)
        #expect(typed == "a")
        #expect(!typed.contains("\u{7F}"))
    }

    @Test("SearchFieldCaret never touches a non-search field editor or NSSecureTextField (Security)")
    func whenNonSearchFieldIsFocused_thenSearchFieldCaretLeavesItUntouched() throws {
        let win = Self.makeWindow()
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        let renameField = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        renameField.setAccessibilityIdentifier("card-rename")
        let passwordField = NSSecureTextField(frame: NSRect(x: 0, y: 30, width: 120, height: 24))
        content.addSubview(renameField)
        content.addSubview(passwordField)
        win.contentView = content

        #expect(win.makeFirstResponder(renameField))
        let renameEditor = try #require(win.firstResponder as? NSTextView)
        SearchFieldCaret.arm()
        SearchFieldCaret.settle(renameEditor, expectedText: "leaked-query")
        #expect(renameEditor.string.isEmpty)

        #expect(win.makeFirstResponder(passwordField))
        let passwordEditor = try #require(win.firstResponder as? NSTextView)
        SearchFieldCaret.settle(passwordEditor, expectedText: "leaked-query")
        #expect(passwordEditor.string.isEmpty)
        SearchFieldCaret.disarm()
    }

    @Test("Covered multi-selection never exposes Select, Pin, Move, Mark, Expiry, or Privacy (ADR 0003)")
    func whenMultiSelectionIsCovered_thenOnlyUseRevealAndDeleteRemain() {
        var facts = CardMenuFacts(platform: .mac, type: .text)
        facts.isCovered = true
        facts.selectionCount = 2
        facts.selectionIsText = true
        facts.offersSelect = true
        facts.reveal = .canShow

        let entries = Set(CardMenuModel.layout(for: facts).all)
        #expect(!entries.contains(.selectClips))
        #expect(!entries.contains(.pin))
        #expect(!entries.contains(.moveToCollection))
        #expect(!entries.contains(.mark))
        #expect(!entries.contains(.setExpiry))
        #expect(!entries.contains(.privacy))
        #expect(entries.contains(.show))
        #expect(entries.contains(.delete))
    }
}
