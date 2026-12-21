// SPDX-License-Identifier: MIT
import Foundation

/// The recent searches shown when the search field is empty, stored as one string in preferences.
public enum SearchHistory {
    public static let defaultsKey = Setting.searchHistory.name
    static let limit = 10

    /// `entries` after `query` is searched: newest first, no duplicates, at most `limit`.
    public static func recording(_ query: String, in entries: [String]) -> [String] {
        let cleaned = query.trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty else { return entries }
        // A pasted card number or token typed into search must not sit in the recent searches.
        guard SensitiveContentDetector.detectAnywhere(in: cleaned) == nil else { return entries }
        return Array(([cleaned] + entries.filter { $0 != cleaned }).prefix(limit))
    }
}
