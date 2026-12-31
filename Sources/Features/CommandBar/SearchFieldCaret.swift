// SPDX-License-Identifier: MIT
import AppKit

/// A text field that takes focus selects its text, so the next key would replace what a person had just typed on the
/// shelf. The search field puts its caret at the end once it has focus, and a key that arrives in the moment between
/// the
/// focus and that placement does it first (the search is armed when it opens, and the first of the two to run disarms
/// it).
@MainActor
enum SearchFieldCaret {
    private static var isArmed = false

    static func arm() {
        isArmed = true
    }

    static func disarm() {
        isArmed = false
    }

    /// True when `editor` is safe to treat as a search field editor (never a password field, multi-line editor when
    /// `requireFieldEditor` is set, or a control carrying another accessibility identifier).
    static func isEligibleSearchEditor(_ editor: NSTextView, requireFieldEditor: Bool = false) -> Bool {
        guard !(editor.delegate is NSSecureTextField),
              editor.accessibilitySubrole() != .secureTextField else { return false }
        if requireFieldEditor, !editor.isFieldEditor { return false }
        if let control = editor.delegate as? NSControl {
            let identifier = control.accessibilityIdentifier()
            if !identifier.isEmpty, identifier != AccessibilityID.searchField { return false }
        }
        return true
    }

    static func placeAtEnd(expectedText: String? = nil) {
        guard isArmed else { return }
        let window = NSApp.keyWindow ?? NSApp.windows.first { $0.isKeyWindow }
        guard let editor = window?.firstResponder as? NSTextView,
              isEligibleSearchEditor(editor, requireFieldEditor: true) else { return }
        settle(editor, expectedText: expectedText)
    }

    static func settle(_ editor: NSTextView, expectedText: String? = nil) {
        guard isArmed, isEligibleSearchEditor(editor) else { return }
        isArmed = false
        if let expectedText, !expectedText.isEmpty,
           editor.string.isEmpty || (expectedText.hasPrefix(editor.string) && expectedText.count > editor.string.count)
        {
            editor.string = expectedText
        }
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
    }
}
