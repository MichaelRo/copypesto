// SPDX-License-Identifier: MIT
import SwiftUI

/// What the library page and the focused card can do, for the keyboard shortcuts and the iPad's menu bar (and the
/// list a held ⌘ shows).
struct ListCommandActions {
    var newNote: (() -> Void)?
    var search: (() -> Void)?
    var toggleDetail: (() -> Void)?
    var copySelected: (() -> Void)?
    var copyAtSlot: ((Int) -> Void)?
    var quickCopyCount = 0
    var openSettings: (() -> Void)?
}

struct ClipCommandActions {
    let isPinned: Bool
    let copy: () -> Void
    let togglePin: () -> Void
    let delete: () -> Void
}

enum LibraryQuickCopy {
    static let slots = 1...9

    static func clipID(forSlot slot: Int, in topNine: [UUID]) -> UUID? {
        guard slots.contains(slot), topNine.indices.contains(slot - 1) else { return nil }
        return topNine[slot - 1]
    }

    @MainActor
    static func isBlocked(library: LibraryModel, appState: MobileAppState, lockedScope: UUID?) -> Bool {
        lockedScope != nil
            || hasSecurityBlock(appState)
            || hasModalPresentation(library: library, appState: appState)
            || library.isSearching
            || library.isSelecting
            || library.openClipID != nil
    }

    @MainActor
    static func hasModalPresentation(library: LibraryModel, appState: MobileAppState) -> Bool {
        hasAppSheetOrFlow(appState) || hasLibrarySheetOrAlert(library)
    }

    @MainActor
    private static func hasSecurityBlock(_ appState: MobileAppState) -> Bool {
        appState.isHistoryLocked
            || appState.keyRecoveryState != nil
            || appState.secretReveal.isContentCovered
    }

    @MainActor
    private static func hasAppSheetOrFlow(_ appState: MobileAppState) -> Bool {
        appState.pendingFill != nil
            || appState.decodedJWT != nil
            || appState.showsAI
            || appState.showsWelcome
            || appState.pendingCollectionImport != nil
            || appState.pendingHardSecretOverrideID != nil
            || (appState.sync?.flow ?? .idle) != .idle
            || appState.sync?.pendingJoin != nil
    }

    @MainActor
    private static func hasLibrarySheetOrAlert(_ library: LibraryModel) -> Bool {
        let hasInlineEdit = library.previewClipID != nil || library.textEdit != nil || library.renamingClipID != nil
        let hasSheet = library.showsSettings
            || library.showsQuickInsertSetup
            || library.isComposing
            || library.snippetEditor != nil
            || library.picksSyncFolder
            || library.isNamingCollection
            || library.isImportingCollection
            || library.editingCollection != nil
            || library.pendingDelete != nil
            || library.sharing != nil
        return hasInlineEdit || hasSheet
    }
}

extension FocusedValues {
    @Entry var listCommands: ListCommandActions?
    @Entry var clipCommands: ClipCommandActions?
}

struct LibraryCommands: Commands {
    let router: LibraryCommandRouter
    @FocusedValue(\.listCommands) private var list
    @FocusedValue(\.clipCommands) private var clip

    private var activeList: ListCommandActions? {
        list ?? router.listActions
    }

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings\u{2026}") { activeList?.openSettings?() }
                .keyboardShortcut(",", modifiers: .command)
                .disabled(activeList?.openSettings == nil)
        }
        CommandGroup(replacing: .newItem) {
            Button("New Note") { activeList?.newNote?() }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(activeList?.newNote == nil)
        }
        CommandGroup(after: .pasteboard) {
            Button(activeList?.copySelected != nil ? "Copy Selected" : "Copy Clip") {
                if let copySelected = activeList?.copySelected {
                    copySelected()
                } else {
                    clip?.copy()
                }
            }
            .keyboardShortcut("c", modifiers: [.shift, .command])
            .disabled(activeList?.copySelected == nil && clip == nil)
            Menu("Copy Clip by Number") {
                ForEach(LibraryQuickCopy.slots, id: \.self) { slot in
                    Button("Copy Clip \(slot)") { activeList?.copyAtSlot?(slot) }
                        .keyboardShortcut(KeyEquivalent(Character("\(slot)")), modifiers: .command)
                        .disabled(activeList?.copyAtSlot == nil || (activeList?.quickCopyCount ?? 0) < slot)
                }
            }
            Button(clip?.isPinned == true ? "Unpin" : "Pin") { clip?.togglePin() }
                .keyboardShortcut("p", modifiers: [.shift, .command])
                .disabled(clip == nil)
            Button("Delete Clip") { clip?.delete() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(clip == nil)
        }
        CommandGroup(replacing: .textEditing) {
            Button("Search") { activeList?.search?() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(activeList?.search == nil)
        }
        CommandGroup(after: .sidebar) {
            Button("Show Details") { activeList?.toggleDetail?() }
                .keyboardShortcut("i", modifiers: .command)
                .disabled(activeList?.toggleDetail == nil)
        }
    }
}
