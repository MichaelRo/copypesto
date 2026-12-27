// SPDX-License-Identifier: MIT
import AppKit
import CryptoKit
import Foundation
import PestoCore
import SwiftData
import Testing
@testable import Pesto

@Suite("Edit menu Undo/Redo and Clip window chips (B48, UX 7)")
@MainActor
struct EditMenuUndoTests {
    @Test("EditMenuUndo installs live validating items into an Edit menu and hides labels when History Lock is on")
    func whenInstalledInEditMenu_thenTitlesValidateLiveAndRespectLock() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container)
        let payload = Data("undo me".utf8)
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: payload, payloadString: "undo me",
            contentHash: SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        ))
        let id = try #require(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first?.id)
        try await service.deleteItem(id: id)

        let state = AppState()
        state.storageService = service
        let menuUndo = EditMenuUndo(appState: state)

        let mainMenu = NSMenu()
        let editContainer = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: NSSelectorFromString("redo:"), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editContainer.submenu = editMenu
        mainMenu.addItem(editContainer)

        #expect(menuUndo.install(into: mainMenu))
        #expect(editMenu.items[0] === menuUndo.undoItem)
        #expect(editMenu.items[1] === menuUndo.redoItem)
        #expect(editMenu.items.count == 4)

        #expect(menuUndo.validateMenuItem(menuUndo.undoItem))
        #expect(menuUndo.undoItem.title == "Undo Delete 1 clip")
        #expect(!menuUndo.validateMenuItem(menuUndo.redoItem))
        #expect(menuUndo.redoItem.title == "Redo")

        state.isHistoryLocked = true
        #expect(!menuUndo.validateMenuItem(menuUndo.undoItem))
        #expect(menuUndo.undoItem.title == "Undo")
        #expect(menuUndo.currentUndoTitle == "Undo")
        #expect(menuUndo.currentRedoTitle == "Redo")
    }

    @Test("Clip window Pin chip reads Pin when unpinned and Pinned when pinned")
    func whenClipPinStateChanges_thenChipLabelAndIconMatch() {
        let unpinned = ClipWindowChips.pinChip(isPinned: false)
        #expect(unpinned.label == "Pin")
        #expect(unpinned.icon == "pin")

        let pinned = ClipWindowChips.pinChip(isPinned: true)
        #expect(pinned.label == "Pinned")
        #expect(pinned.icon == "pin.fill")
    }
}
