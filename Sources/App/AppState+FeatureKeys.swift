// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

extension AppState {
    /// For a button of backup or sync: says what macOS will ask for, then lets it ask. True when every key is open.
    func openKeys(_ keys: FeatureKeys, for feature: KeychainRequestWords.Feature) async -> Bool {
        await keys.open { need in
            guard let words = KeychainRequestWords(need, for: feature) else { return true }
            return await Self.confirm(words)
        }
    }

    private static func confirm(_ words: KeychainRequestWords) async -> Bool {
        let alert = NSAlert()
        alert.messageText = words.title
        alert.informativeText = words.text
        alert.addButton(withTitle: String(localized: "Continue"))
        alert.addButton(withTitle: String(localized: "Not Now")).keyEquivalent = "\u{1b}"
        guard let window = NSApp.keyWindow, window.attachedSheet == nil else {
            return alert.runModal() == .alertFirstButtonReturn
        }
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }
}
