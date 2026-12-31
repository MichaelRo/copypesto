// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

/// A text field that takes focus selects its text, so the next key would replace what a person had just typed on the
/// shelf. The search field puts its caret at the end once it has focus, and a key that arrives in the moment between
/// the
/// focus and that placement does it first (the search is armed when it opens, and the first of the two to run disarms
/// it).
@MainActor
enum SearchFieldCaret {
    /// Scoped by `GridHost` so deactivating search in Shelf never disarms a search just armed in Floating Window.
    private static var armedHost: GridHost?
    /// Refcounted while any inline card-title `TextField` is mounted on the shelf so `KeyNavCoordinator` and
    /// `SearchFieldCaret` never mistake the SwiftUI rename field editor for the search field, even across handoffs.
    private static var activeRenameCount = 0

    static var isRenamingCardTitle: Bool {
        activeRenameCount > 0
    }

    static func beginCardTitleRename() {
        activeRenameCount += 1
        disarmAll()
    }

    static func endCardTitleRename() {
        activeRenameCount = max(0, activeRenameCount - 1)
    }

    /// A rename field that never reported its disappearance (a pooled cell, a closing window) must not leave the
    /// search caret disarmed for the rest of the session: the shelf closing starts the count again.
    static func resetCardTitleRenames() {
        activeRenameCount = 0
    }

    static func arm(for host: GridHost = .shelf) {
        guard !isRenamingCardTitle else { return }
        armedHost = host
    }

    static func disarm(for host: GridHost = .shelf) {
        if armedHost == host {
            armedHost = nil
        }
    }

    static func disarmAll() {
        armedHost = nil
    }

    /// True when `editor` is safe to treat as a search field editor (never a password field, multi-line editor when
    /// `requireFieldEditor` is set, inline card rename, or a control carrying another accessibility identifier).
    static func isEligibleSearchEditor(_ editor: NSTextView, requireFieldEditor: Bool = false) -> Bool {
        guard !isRenamingCardTitle else { return false }
        guard !(editor.delegate is NSSecureTextField),
              editor.accessibilitySubrole() != .secureTextField else { return false }
        if requireFieldEditor, !editor.isFieldEditor { return false }
        if let control = editor.delegate as? NSControl {
            let identifier = control.accessibilityIdentifier()
            if !identifier.isEmpty, identifier != AccessibilityID.searchField { return false }
        }
        return true
    }

    static func placeAtEnd(for host: GridHost = .shelf, expectedText: String? = nil) {
        guard armedHost == host else { return }
        let window = NSApp.keyWindow ?? NSApp.windows.first { $0.isKeyWindow }
        guard let editor = window?.firstResponder as? NSTextView,
              isEligibleSearchEditor(editor, requireFieldEditor: true) else { return }
        settle(editor, for: host, expectedText: expectedText)
    }

    static func settle(_ editor: NSTextView, for host: GridHost = .shelf, expectedText: String? = nil) {
        guard armedHost == host, isEligibleSearchEditor(editor) else { return }
        armedHost = nil
        if let expectedText, !expectedText.isEmpty,
           editor.string.isEmpty || (expectedText.hasPrefix(editor.string) && expectedText.count > editor.string.count)
        {
            editor.string = expectedText
        }
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
    }
}
