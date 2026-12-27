// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

/// The Edit menu's Undo and Redo. A text field being edited keeps its own text undo; otherwise they undo and redo the
/// last delete or change to a clip or collection (ADR 0008), named in the title ("Undo Delete 3 Clips"). The shelf is a
/// panel that never becomes key, so its own keys are handled by `KeyNavCoordinator`; this is for the Settings window.
@MainActor
final class EditMenuUndo: NSObject, NSMenuItemValidation {
    private weak var appState: AppState?

    private(set) lazy var undoItem = makeItem(title: "Undo", action: #selector(undo(_:)), key: "z", flags: .command)
    private(set) lazy var redoItem = makeItem(
        title: "Redo", action: #selector(redo(_:)), key: "z", flags: [.command, .shift]
    )

    init(appState: AppState) {
        self.appState = appState
    }

    private func makeItem(title: String.LocalizationValue, action: Selector, key: String, flags: NSEvent.ModifierFlags)
    -> NSMenuItem {
        let item = NSMenuItem(title: String(localized: title), action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = flags
        item.target = self
        return item
    }

    /// Mounts the live-validating Undo and Redo items into SwiftUI's Edit submenu in place without replacing
    /// `NSApp.mainMenu` (B48), so titles and enabled state stay synced with both `NSText` and `UndoHistory`.
    @discardableResult
    func install(into mainMenu: NSMenu?) -> Bool {
        guard let editMenu = Self.findEditSubmenu(in: mainMenu) else { return false }
        if editMenu.items.contains(where: { $0 === undoItem }),
           editMenu.items.contains(where: { $0 === redoItem })
        {
            return true
        }
        var insertAt = 0
        var removedAny = false
        for index in editMenu.items.indices.reversed() {
            let item = editMenu.items[index]
            let isUndo = item.action == #selector(undo(_:))
                || (item.keyEquivalent.lowercased() == "z" && item.keyEquivalentModifierMask == .command)
            let isRedo = item.action == #selector(redo(_:))
                || (item.keyEquivalent.lowercased() == "z" && item.keyEquivalentModifierMask == [.command, .shift])
            if isUndo || isRedo {
                insertAt = removedAny ? min(insertAt, index) : index
                editMenu.removeItem(at: index)
                removedAny = true
            }
        }
        undoItem.menu?.removeItem(undoItem)
        redoItem.menu?.removeItem(redoItem)
        let targetIndex = min(insertAt, editMenu.items.count)
        editMenu.insertItem(undoItem, at: targetIndex)
        editMenu.insertItem(redoItem, at: targetIndex + 1)
        if !removedAny, editMenu.items.count > targetIndex + 2, !editMenu.items[targetIndex + 2].isSeparatorItem {
            editMenu.insertItem(.separator(), at: targetIndex + 2)
        }
        return true
    }

    private static func findEditSubmenu(in mainMenu: NSMenu?) -> NSMenu? {
        guard let mainMenu else { return nil }
        for item in mainMenu.items {
            guard let submenu = item.submenu else { continue }
            let hasEditAction = submenu.items.contains {
                $0.action == #selector(NSText.cut(_:))
                    || $0.action == #selector(NSText.copy(_:))
                    || $0.action == #selector(NSText.paste(_:))
                    || $0.action == #selector(undo(_:))
            }
            if hasEditAction || item.title == "Edit" || submenu.title == "Edit" {
                return submenu
            }
        }
        return nil
    }

    /// The text being edited in the key window, which owns ⌘Z while the cursor is in it.
    private var textUndoManager: UndoManager? {
        (NSApp.keyWindow?.firstResponder as? NSText)?.undoManager
    }

    var currentUndoTitle: String {
        if textUndoManager != nil { return String(localized: "Undo") }
        guard let appState, !appState.refusesHistoryChanges, let history = appState.undoHistory else {
            return String(localized: "Undo")
        }
        return UndoText.menuTitle(undo: history.undoLabel)
    }

    var currentRedoTitle: String {
        if textUndoManager != nil { return String(localized: "Redo") }
        guard let appState, !appState.refusesHistoryChanges, let history = appState.undoHistory else {
            return String(localized: "Redo")
        }
        return UndoText.menuTitle(redo: history.redoLabel)
    }

    func performUndo() {
        if let manager = textUndoManager { manager.undo() } else { appState?.performUndo() }
    }

    func performRedo() {
        if let manager = textUndoManager { manager.redo() } else { appState?.performRedo() }
    }

    @objc
    private func undo(_: Any?) {
        performUndo()
    }

    @objc
    private func redo(_: Any?) {
        performRedo()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let isRedo = item === redoItem
        if let manager = textUndoManager {
            item.title = isRedo ? String(localized: "Redo") : String(localized: "Undo")
            return isRedo ? manager.canRedo : manager.canUndo
        }
        guard let appState, !appState.refusesHistoryChanges, let history = appState.undoHistory else {
            item.title = isRedo ? String(localized: "Redo") : String(localized: "Undo")
            return false
        }
        let label = isRedo ? history.redoLabel : history.undoLabel
        item.title = isRedo ? UndoText.menuTitle(redo: label) : UndoText.menuTitle(undo: label)
        return label != nil
    }
}
