// SPDX-License-Identifier: MIT
import Foundation

/// A copy the keyboard saved into the inbox, shown as a card until Pesto has made it a clip (ADR 0104). It names the
/// inbox file it was sealed into, so the keyboard can tell when the app has taken it.
public struct KeyboardAddition: Codable, Equatable, Sendable {
    public let entry: QuickInsertEntry
    public let inboxFile: String

    public init(entry: QuickInsertEntry, inboxFile: String) {
        self.entry = entry
        self.inboxFile = inboxFile
    }
}

public extension QuickInsertSet {
    /// The set with the keyboard's additions first among its recent clips, newest first; a text the set already
    /// carries is not repeated, and a locked set shows none.
    func showing(_ additions: [KeyboardAddition]) -> QuickInsertSet {
        guard !isLocked else { return self }
        var carried = Set(entries.filter { $0.kind != .image }.map(\.text))
        let added = additions.map(\.entry).sorted { $0.date > $1.date }.filter {
            $0.kind == .image || carried.insert($0.text).inserted
        }
        guard !added.isEmpty else { return self }
        return QuickInsertSet(
            createdAt: createdAt, entries: added + entries, collections: collections,
            returnsAfterInsert: returnsAfterInsert, accent: accent, keyboardSize: keyboardSize,
            keyboardEnabled: keyboardEnabled, autoFillEnabled: autoFillEnabled,
            isLocked: isLocked, expiresAt: expiresAt, appIcons: appIcons, capture: capture
        )
    }
}
