// SPDX-License-Identifier: MIT
import Foundation

/// A copy the keyboard saved into the inbox while it is open (ADR 0104). It lives only in the keyboard's memory, shown
/// first among the recent clips until Pesto adds it to the set itself; it is never written anywhere but the sealed
/// inbox.
public struct KeyboardSavedCopy: Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let isRemote: Bool
    public let date: Date

    public init(id: UUID = UUID(), text: String, isRemote: Bool, date: Date) {
        self.id = id
        self.text = text
        self.isRemote = isRemote
        self.date = date
    }

    /// The card it shows as, or nil for what the set never carries: blank text, text over the set's limit, a secret.
    public var entry: QuickInsertEntry? {
        let line = text.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
        guard let line, text.utf8.count <= QuickInsertPolicy.maxEntryBytes,
              SensitiveContentDetector.detect(in: text) == nil else { return nil }
        return QuickInsertEntry(
            id: id, section: .recent, kind: Self.isLink(text) ? .url : .text,
            title: EncodedText.prefix(line, maxCharacters: QuickInsertPolicy.maxTitleCharacters), text: text,
            expandsOnInsert: false,
            fromAnotherDevice: isRemote, date: date, sourceIsThisDevice: !isRemote
        )
    }

    private static func isLink(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace), let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased() else { return false }
        return (scheme == "https" || scheme == "http") && url.host?.isEmpty == false
    }
}

public extension QuickInsertSet {
    /// The set with the keyboard's saved copies first among its recent clips, newest first; a copy whose text the set
    /// already carries is not repeated, and a locked set shows none.
    func showing(_ copies: [KeyboardSavedCopy]) -> QuickInsertSet {
        guard !isLocked else { return self }
        var carried = Set(entries.map(\.text))
        let added = copies.sorted { $0.date > $1.date }.compactMap { copy -> QuickInsertEntry? in
            guard let entry = copy.entry, carried.insert(entry.text).inserted else { return nil }
            return entry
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
