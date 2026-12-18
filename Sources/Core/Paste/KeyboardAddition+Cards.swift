// SPDX-License-Identifier: MIT
import Foundation

public extension KeyboardAddition {
    /// A text or link card, or nil for what the set never carries: blank text, text over the set's limit, a secret.
    static func text(_ text: String, isRemote: Bool, date: Date, inboxFile: String) -> KeyboardAddition? {
        let line = text.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
        guard let line, text.utf8.count <= QuickInsertPolicy.maxEntryBytes,
              SensitiveContentDetector.detectAnywhere(in: text) == nil else { return nil }
        let entry = QuickInsertEntry(
            id: UUID(), section: .recent, kind: isLink(text) ? .url : .text,
            title: EncodedText.prefix(line, maxCharacters: QuickInsertPolicy.maxTitleCharacters), text: text,
            expandsOnInsert: false, fromAnotherDevice: isRemote, date: date, sourceIsThisDevice: !isRemote
        )
        return KeyboardAddition(entry: entry, inboxFile: inboxFile)
    }

    /// A picture card from a thumbnail within the set's bound; nil without one.
    static func picture(
        thumbnail: Data, isRemote: Bool, date: Date, inboxFile: String, isAnimated: Bool = false
    )
    -> KeyboardAddition? {
        guard !thumbnail.isEmpty, thumbnail.count <= QuickInsertPolicy.maxThumbnailBytes else { return nil }
        let entry = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .image, title: "", text: "", expandsOnInsert: false,
            fromAnotherDevice: isRemote, date: date, sourceIsThisDevice: !isRemote, thumbnail: thumbnail,
            isAnimated: isAnimated
        )
        return KeyboardAddition(entry: entry, inboxFile: inboxFile)
    }

    private static func isLink(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace), let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased() else { return false }
        return (scheme == "https" || scheme == "http") && url.host?.isEmpty == false
    }
}
