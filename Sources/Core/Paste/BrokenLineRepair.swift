// SPDX-License-Identifier: MIT
import Foundation

/// Fix Broken Lines: text copied from a PDF or recognized in a picture breaks every line at the page's width. Lines
/// inside a paragraph are joined, a word hyphenated across lines is mended, and blank lines and list items keep their
/// own lines.
public enum BrokenLineRepair {
    public static func repaired(_ text: String) -> String {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var paragraphs: [String] = []
        var current: [String] = []
        for rawLine in normalized.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if !current.isEmpty { paragraphs.append(current.joined(separator: "\n")) }
                current = []
                continue
            }
            if let last = current.last, !startsListItem(line) {
                current[current.count - 1] = joined(last, line)
            } else {
                current.append(line)
            }
        }
        if !current.isEmpty { paragraphs.append(current.joined(separator: "\n")) }
        return paragraphs.joined(separator: "\n\n")
    }

    private static func joined(_ previous: String, _ next: String) -> String {
        guard previous.hasSuffix("-"), let next0 = next.first else { return previous + " " + next }
        let beforeHyphen = previous.dropLast().last
        guard let beforeHyphen, beforeHyphen.isLetter || beforeHyphen.isNumber else { return previous + " " + next }
        // A lowercase continuation is a word split by the page width; a capital or a digit is a real hyphen
        // (Jean-Paul, 10-12). "well-known" split at its hyphen loses it; nothing in the text tells the two apart.
        if next0.isLowercase, beforeHyphen.isLetter {
            return String(previous.dropLast()) + next
        }
        return previous + next
    }

    private static func startsListItem(_ line: String) -> Bool {
        line.range(of: "^([-*•‣◦]|\\d{1,3}[.)])\\s", options: .regularExpression) != nil
    }
}
