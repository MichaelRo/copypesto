// SPDX-License-Identifier: MIT
import Foundation

public enum FieldEditCommand: Equatable, Sendable {
    case cut
    case copy
    case paste
    case selectAll
    case undo
    case redo

    private static let byCharacter: [String: FieldEditCommand] = [
        "x": .cut, "c": .copy, "v": .paste, "a": .selectAll, "z": .undo
    ]
    private static let byUSKeyCode: [UInt16: FieldEditCommand] = [
        7: .cut, 8: .copy, 9: .paste, 0: .selectAll, 6: .undo
    ]

    /// Matched like `ShelfCommand` (`ShortcutKeyMatch`). Shift only turns ⌘Z into redo; with the other letters it is
    /// not an
    /// Edit command.
    public static func resolve(
        characters: String?, keyCode: UInt16, shift: Bool, typedCharacters: String? = nil
    )
    -> FieldEditCommand? {
        let command = ShortcutKeyMatch.command(
            characters: characters, typedCharacters: typedCharacters, keyCode: keyCode,
            byCharacter: byCharacter, byUSKeyCode: byUSKeyCode
        )
        guard shift else { return command }
        return command == .undo ? .redo : nil
    }
}
