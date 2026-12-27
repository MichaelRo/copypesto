// SPDX-License-Identifier: MIT
import Foundation

/// Finds the command of a ⌘ key by the character it prints, as a menu item's key equivalent does. A keyboard whose
/// letters are not Latin (Hebrew, Russian, Greek, Arabic) prints none of the shortcut's letters, so there the letter
/// macOS gives with ⌘ held answers, and then the key's position on a US keyboard. A Latin letter that is no command
/// ("ü", or "q" where a US keyboard has A) is never matched by position.
enum ShortcutKeyMatch {
    static func command<Command>(
        characters: String?, typedCharacters: String?, keyCode: UInt16,
        byCharacter: [String: Command], byUSKeyCode: [UInt16: Command]
    )
    -> Command? {
        guard let base = characters?.lowercased(), !base.isEmpty else { return byUSKeyCode[keyCode] }
        if let command = byCharacter[base] { return command }
        guard isNonLatinLetter(base) else { return nil }
        return typedCharacters.flatMap { byCharacter[$0.lowercased()] } ?? byUSKeyCode[keyCode]
    }

    static func isNonLatinLetter(_ text: String) -> Bool {
        guard let scalar = text.unicodeScalars.first, scalar.properties.isAlphabetic else { return false }
        let latinExtendedAdditional: ClosedRange<UInt32> = 0x1E00...0x1EFF
        return scalar.value >= 0x0370 && !latinExtendedAdditional.contains(scalar.value)
    }
}
