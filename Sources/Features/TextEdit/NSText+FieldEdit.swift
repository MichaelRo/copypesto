// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

extension FieldEditCommand {
    /// The editing command of a ⌘ key, on a keyboard of any script; nil with ⌥ or ⌃ held.
    @MainActor
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard flags.subtracting(.shift) == .command, let command = Self.resolve(
            characters: event.charactersIgnoringModifiers, keyCode: event.keyCode, shift: flags.contains(.shift),
            typedCharacters: event.characters
        ) else { return nil }
        self = command
    }
}

extension NSText {
    /// For a text in a window whose app has no Edit menu to route the keys.
    func perform(_ command: FieldEditCommand) {
        switch command {
        case .cut: cut(nil)
        case .copy: copy(nil)
        case .paste: paste(nil)
        case .selectAll: selectAll(nil)
        case .undo: undoManager?.undo()
        case .redo: undoManager?.redo()
        }
    }
}
