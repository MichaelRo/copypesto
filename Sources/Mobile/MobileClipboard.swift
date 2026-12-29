// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import UIKit
import UniformTypeIdentifiers

/// The one place the iOS app writes to the clipboard. A secret stays on this device (never Universal Clipboard) and
/// leaves the clipboard after `secretLifetime`, as a password manager's copy does.
enum MobileClipboard {
    static let secretLifetime: TimeInterval = 120
    @MainActor private static var lastWrite: (board: UIPasteboard.Name, type: String)?
    /// Notified after every write so `MobileAppState` hides the toolbar PasteButton across all copy paths.
    @MainActor static var onWrite: ((UIPasteboard, UserDefaults) -> Void)?

    static func options(protected: Bool, now: Date = .now) -> [UIPasteboard.OptionsKey: Any] {
        guard protected else { return [:] }
        return [.localOnly: true, .expirationDate: now.addingTimeInterval(secretLifetime)]
    }

    static func items(for content: ClipContent) -> [[String: Any]] {
        switch content {
        case let .text(text):
            [[UTType.utf8PlainText.identifier: text]]
        case let .link(url, text):
            [[UTType.url.identifier: url, UTType.utf8PlainText.identifier: text]]
        case let .picture(data, typeIdentifier):
            [[typeIdentifier: data]]
        }
    }

    @MainActor
    static func write(
        _ content: ClipContent, protected: Bool, to pasteboard: UIPasteboard = AppPasteboard.general, now: Date = .now,
        defaults: UserDefaults = AppDefaults.store
    ) {
        // UIKit can publish the new change count at the end of the event loop.
        let type = "\(AppIdentity.bundleID).clipboard-write.\(UUID().uuidString.lowercased())"
        lastWrite = (pasteboard.name, type)
        let tagged = items(for: content).map { $0.merging([type: Data([0])]) { original, _ in original } }
        pasteboard.setItems(tagged, options: options(protected: protected, now: now))
        defaults.set(pasteboard.changeCount, for: Setting.lastSeenPasteboardChange)
        onWrite?(pasteboard, defaults)
    }

    @MainActor
    static func isOwnWrite(on pasteboard: UIPasteboard) -> Bool {
        guard let lastWrite, lastWrite.board == pasteboard.name else { return false }
        return pasteboard.contains(pasteboardTypes: [lastWrite.type])
    }

    #if DEBUG || PESTO_TEST_HOOKS
    @MainActor
    static func simulateExternalCopy(_ text: String) {
        AppPasteboard.general.setItems(items(for: .text(text)), options: [:])
    }
    #endif
}
