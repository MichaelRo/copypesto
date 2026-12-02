// SPDX-License-Identifier: MIT
import Foundation

/// How one text clip becomes a paste stack (ADR 0087): one item per line, or one per tab-separated cell, read row by
/// row, the way a range copied from a spreadsheet arrives.
public enum StackSplit: String, CaseIterable, Sendable {
    case lines
    case cells

    public static func parts(of text: String, by split: StackSplit) -> [String] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        switch split {
        case .lines:
            return lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        case .cells:
            return lines.flatMap { $0.components(separatedBy: "\t") }
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        }
    }

    /// The largest clip a split reads: a stack holds 100 parts and 50 MB, and the whole text is read on the main actor.
    public static let maxClipBytes = 1_000_000

    /// A text or code clip that is neither filtered, still being checked, nor too big. A secret qualifies: its parts
    /// stay protected and are pasted without being shown, as the clip itself would be (ADR 0003).
    public static func isEligible(_ item: ClipboardItem) -> Bool {
        (item.type == .text || item.type == .code) && !item.isNSFW && !item.analysisPending
            && item.byteSize <= maxClipBytes
    }

    /// The splits a card's menu offers, judged on the preview so opening the menu decrypts nothing large.
    public static func offered(for item: ClipboardItem) -> [StackSplit] {
        isEligible(item) ? offered(for: item.displayPreviewText) : []
    }

    /// The text to split: the whole decrypted clip. Nil for a clip that does not qualify or whose saved data will not
    /// open; the preview is never split in its place. A clip with no blob (an old snippet) is its preview.
    public static func wholeText(of item: ClipboardItem) -> String? {
        guard isEligible(item) else { return nil }
        guard let blob = item.blob else { return item.displayPreviewText }
        return blob.decryptedText()
    }

    /// The splits worth offering: each must give two parts or more, and cells must give more than lines do.
    public static func offered(for text: String) -> [StackSplit] {
        let lineCount = parts(of: text, by: .lines).count
        var offered: [StackSplit] = lineCount >= 2 ? [.lines] : []
        if text.contains("\t") {
            let cellCount = parts(of: text, by: .cells).count
            if cellCount >= 2, cellCount > lineCount { offered.append(.cells) }
        }
        return offered
    }
}
