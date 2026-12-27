// SPDX-License-Identifier: MIT
import Foundation

/// Whether the search text reads like a request in words ("links from slack last week") rather than a term to look
/// for. It decides whether the Ask button is offered, and whether Return asks when a search finds nothing; Return
/// otherwise pastes the focused result, and ⌘Return always asks.
public enum AskHeuristic {
    private static let intentWords: Set<String> = [
        "what", "which", "where", "when", "who", "how", "find", "show", "get", "search", "give", "list",
        "today", "yesterday", "week", "month", "recent", "recently", "ago", "last", "from",
        "link", "links", "url", "urls", "image", "images", "picture", "pictures", "screenshot", "screenshots",
        "photo", "photos", "code", "snippet", "snippets", "file", "files", "document", "documents", "color", "colors",
        "sensitive", "secret", "secrets", "password", "passwords", "token", "tokens", "remote", "synced",
        "emails", "meetings", "tracking"
    ]

    public static func looksLikeQuestion(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("@") else { return false }
        if trimmed.hasSuffix("?") || trimmed.hasSuffix("\u{FF1F}") { return true }
        let words = trimmed.split(whereSeparator: \.isWhitespace)
            .map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        if words.count >= 3 { return true }
        return words.count == 2 && words.contains { intentWords.contains($0) }
    }

    /// Ask is offered for any typed text (on the Mac and iOS alike), drawn forward when it reads like a question, and
    /// put away once Ask has applied what the field now holds, until something else is typed.
    public static func offersAsk(text: String, lastAppliedKeywords: String?) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        return trimmed != (lastAppliedKeywords ?? "")
    }

    /// Return asks when literal search found nothing and the query is a question or at least two non-`@` words in
    /// any language (so short non-English queries like "תמונות היום" or "imágenes ayer" work on Return without
    /// per-language word tables).
    public static func returnAsks(text: String, resultCount: Int) -> Bool {
        guard resultCount == 0 else { return false }
        if looksLikeQuestion(text) { return true }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("@") else { return false }
        let words = trimmed.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }
        return words.count >= 2
    }
}
