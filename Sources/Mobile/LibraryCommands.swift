// SPDX-License-Identifier: MIT
import SwiftUI

/// What the library page and the focused card can do, for the keyboard shortcuts and the iPad's menu bar (and the
/// list a held ⌘ shows).
struct ListCommandActions {
    let newNote: () -> Void
    let search: () -> Void
    let toggleDetail: () -> Void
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
        appState.isHistoryLockedNow()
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
        let hasInlineEdit = library.previewClipID != nil || library.textEdit != nil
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
    @FocusedValue(\.listCommands) private var list
    @FocusedValue(\.clipCommands) private var clip

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings\u{2026}") { list?.openSettings?() }
                .keyboardShortcut(",", modifiers: .command)
                .disabled(list?.openSettings == nil)
        }
        CommandGroup(replacing: .newItem) {
            Button("New Note") { list?.newNote() }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(list == nil)
        }
        CommandGroup(after: .pasteboard) {
            Button(list?.copySelected != nil ? "Copy Selected" : "Copy Clip") {
                if let copySelected = list?.copySelected {
                    copySelected()
                } else {
                    clip?.copy()
                }
            }
            .keyboardShortcut("c", modifiers: [.shift, .command])
            .disabled(list?.copySelected == nil && clip == nil)
            Menu("Copy Clip by Number") {
                ForEach(LibraryQuickCopy.slots, id: \.self) { slot in
                    Button("Copy Clip \(slot)") { list?.copyAtSlot?(slot) }
                        .keyboardShortcut(KeyEquivalent(Character("\(slot)")), modifiers: .command)
                        .disabled(list?.copyAtSlot == nil || (list?.quickCopyCount ?? 0) < slot)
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
            Button("Search") { list?.search() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(list == nil)
        }
        CommandGroup(after: .sidebar) {
            Button("Show Details") { list?.toggleDetail() }
                .keyboardShortcut("i", modifiers: .command)
                .disabled(list == nil)
        }
    }
}
