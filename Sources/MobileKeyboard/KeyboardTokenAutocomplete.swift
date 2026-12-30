// SPDX-License-Identifier: MIT
import Foundation
import PestoExtensionCore
import PestoMobileUI

/// Zero-height inline `@` and `from:` autocomplete suggestions shown inside the keyboard's existing match row
/// only while the user is actively typing a trailing `@` or `from:` token (D5, ADR 0022).
enum KeyboardTokenAutocomplete {
    static func suggestions(for rawQuery: String, in menu: KeyboardMenu, limit: Int = 6) -> [SearchTokenHint] {
        guard !rawQuery.isEmpty, !(rawQuery.last?.isWhitespace ?? true) else { return [] }
        let trailing = rawQuery.split(whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
        let lower = trailing.lowercased()
        if lower.hasPrefix("from:") {
            let prefix = String(lower.dropFirst(5))
            return sourceHints(prefix: prefix, in: menu, limit: limit)
        }
        guard lower.hasPrefix("@") else { return [] }
        let prefix = String(lower.dropFirst())
        if prefix.hasPrefix("app:") {
            return sourceHints(prefix: String(prefix.dropFirst(4)), in: menu, limit: limit)
        }
        return builtInHints(prefix: prefix, in: menu, limit: limit)
    }

    /// Replaces the trailing `@...` or `from:...` token in `rawQuery` with the chosen suggestion plus a trailing space.
    static func replacingTrailingToken(in rawQuery: String, with hint: SearchTokenHint) -> String {
        let suffix = hint.appendsSpace ? "\(hint.token) " : hint.token
        guard let lastSpace = rawQuery.lastIndex(where: \.isWhitespace) else {
            return suffix
        }
        let head = rawQuery[...lastSpace]
        return String(head) + suffix
    }

    private static func builtInHints(prefix: String, in menu: KeyboardMenu, limit: Int) -> [SearchTokenHint] {
        let kinds = menu.availableKinds
        var candidates: [SearchTokenHint] = []
        if menu.hasPinnedEntries {
            candidates.append(SearchTokenHint(
                token: "@pinned", label: String(localized: "Pinned"), symbolName: "pin"
            ))
        }
        if menu.hasSnippetEntries {
            candidates.append(SearchTokenHint(
                token: "@snippets", label: String(localized: "Snippets"), symbolName: "curlybraces"
            ))
        }
        if kinds.contains(.text) {
            candidates.append(SearchTokenHint(
                token: "@text", label: String(localized: "Text"), symbolName: "doc.text"
            ))
        }
        if kinds.contains(.url) {
            candidates.append(SearchTokenHint(
                token: "@link", label: String(localized: "Links"), symbolName: "link"
            ))
        }
        if kinds.contains(.image) {
            candidates.append(SearchTokenHint(
                token: "@image", label: String(localized: "Images"), symbolName: "photo"
            ))
        }
        if kinds.contains(.code) {
            candidates.append(SearchTokenHint(
                token: "@code",
                label: String(localized: "Code"),
                symbolName: "chevron.left.forwardslash.chevron.right"
            ))
        }
        if kinds.contains(.color) {
            candidates.append(SearchTokenHint(
                token: "@color", label: String(localized: "Colors"), symbolName: "paintpalette"
            ))
        }
        candidates.append(contentsOf: [
            SearchTokenHint(token: "@today", label: String(localized: "Today"), symbolName: "calendar"),
            SearchTokenHint(token: "@yesterday", label: String(localized: "Yesterday"), symbolName: "calendar"),
            SearchTokenHint(token: "@week", label: String(localized: "This Week"), symbolName: "calendar"),
            SearchTokenHint(token: "@month", label: String(localized: "This Month"), symbolName: "calendar")
        ])
        if menu.hasRemoteEntries {
            candidates.append(SearchTokenHint(
                token: "@remote", label: String(localized: "Other Devices"), symbolName: "laptopcomputer"
            ))
        }
        if prefix.isEmpty {
            return Array(candidates.prefix(limit))
        }
        let filtered = candidates.filter { hint in
            let body = String(hint.token.dropFirst()).lowercased()
            return body != prefix && (body.hasPrefix(prefix) || hint.label.lowercased().hasPrefix(prefix))
        }
        return Array(filtered.prefix(limit))
    }

    private static func sourceHints(prefix: String, in menu: KeyboardMenu, limit: Int) -> [SearchTokenHint] {
        var result: [SearchTokenHint] = []
        var seenTokens: Set<String> = []
        for source in menu.availableSources {
            let compact = source.name.lowercased().replacingOccurrences(of: " ", with: "")
            let bundle = source.bundleID.lowercased()
            let tokenValue = compact.isEmpty ? bundle : compact
            if !prefix.isEmpty {
                let matches = compact.hasPrefix(prefix)
                    || source.name.lowercased().hasPrefix(prefix)
                    || bundle.contains(prefix)
                guard matches, compact != prefix else { continue }
            }
            let token = "from:\(tokenValue)"
            guard seenTokens.insert(token).inserted else { continue }
            result.append(SearchTokenHint(
                token: token,
                label: source.name,
                symbolName: "app.badge"
            ))
            if result.count >= limit { break }
        }
        return result
    }
}
