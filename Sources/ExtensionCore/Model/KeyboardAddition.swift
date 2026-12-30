// SPDX-License-Identifier: MIT
import Foundation

/// A copy the keyboard saved into the inbox, shown as a card until Pesto has made it a clip (ADR 0022). It names the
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
    /// Adds pending copies and advances the date of the newest stored clip with matching bytes.
    func showing(_ additions: [KeyboardAddition], at now: Date = .now) -> QuickInsertSet {
        if isLockedAt(now) {
            return QuickInsertSet.locked(
                accent: accent, keyboardSize: keyboardSize,
                keyboardEnabled: keyboardEnabled, autoFillEnabled: autoFillEnabled
            ).withCapture(capture)
        }
        guard !additions.isEmpty else { return self }
        var newestByText: [Data: Int] = [:]
        for (index, entry) in entries.enumerated() where entry.kind != .image {
            let key = Data(entry.text.utf8)
            if let previous = newestByText[key], entries[previous].date >= entry.date { continue }
            newestByText[key] = index
        }

        var shown = entries
        var added: [QuickInsertEntry] = []
        var seen = Set<Data>()
        for entry in additions.map(\.entry).sorted(by: { $0.date > $1.date }) {
            if entry.kind == .image {
                added.append(entry)
                continue
            }
            let key = Data(entry.text.utf8)
            guard seen.insert(key).inserted else { continue }
            if let index = newestByText[key] {
                shown[index].advanceDate(to: entry.date)
            } else {
                added.append(entry)
            }
        }
        return QuickInsertSet(
            createdAt: createdAt, entries: added + shown, collections: collections,
            returnsAfterInsert: returnsAfterInsert, accent: accent, keyboardSize: keyboardSize,
            keyboardEnabled: keyboardEnabled, autoFillEnabled: autoFillEnabled,
            isLocked: isLocked, expiresAt: expiresAt, appIcons: appIcons, capture: capture,
            asksWithModel: asksWithModel, hidesWhileCaptured: hidesWhileCaptured
        )
    }
}
