// SPDX-License-Identifier: MIT
import Foundation

public protocol QueryInterpreting: Sendable {
    func interpret(_ question: String) async throws -> AskPestoQuery
}

public struct RuleBasedQueryInterpreter: Sendable {
    public init() {}

    private static let fillers: Set<String> = [
        "the", "a", "an", "my", "me", "i", "that", "this", "those", "these", "from", "of", "in", "on", "at", "to",
        "copied", "copy", "took", "taken", "take", "saved", "save", "made", "make", "captured", "capture",
        "snapped", "shot", "grabbed", "pasted", "paste", "clipped", "clip", "sent", "send", "received", "shared",
        "created", "wrote", "written", "did", "do", "what", "which", "where", "when", "please", "can", "you",
        "find", "show", "get", "search", "for", "about", "with", "and", "or", "was", "were", "had",
        "have", "just", "some", "any", "all", "recent", "recently", "ago", "last", "past", "earlier",
        // Hebrew fillers & capture verbs
        "את", "של", "שלי", "אני", "זה", "זו", "זאת", "אלה", "אלו", "על", "עם", "או", "גם", "כל", "כמה",
        "העתקתי", "העתקה", "שמרתי", "צילמתי", "שלחתי", "קיבלתי", "כתבתי", "הדבקתי", "שיתפתי",
        "מצא", "תמצא", "חפש", "תחפש", "הצג", "תציג", "תראה", "הראה", "תן", "לי", "בבקשה",
        "מה", "איזה", "איפה", "מתי", "לפני", "אחרון", "אחרונה", "אחרונים", "אחרונות", "שעבר", "שעברה",
        "הזה", "הזו", "הזאת", "פריט", "פריטים", "קטע", "קטעים", "קליפ", "קליפים"
    ]

    private static let types: [String: ClipboardType] = [
        "text": .text, "texts": .text, "note": .text, "notes": .text, "plain": .text,
        "link": .url, "links": .url, "url": .url, "urls": .url, "website": .url, "websites": .url,
        "image": .image, "images": .image, "picture": .image, "pictures": .image, "screenshot": .image,
        "screenshots": .image, "photo": .image, "photos": .image,
        "code": .code, "snippet": .code, "snippets": .code,
        "file": .file, "files": .file, "document": .file, "documents": .file,
        "color": .color, "colors": .color, "colour": .color, "colours": .color,
        // Hebrew clip types
        "טקסט": .text, "טקסטים": .text, "פתק": .text, "פתקים": .text, "הערה": .text, "הערות": .text,
        "קישור": .url, "קישורים": .url, "לינק": .url, "לינקים": .url, "אתר": .url, "אתרים": .url,
        "תמונה": .image, "תמונות": .image, "צילום": .image, "צילומים": .image,
        "קוד": .code, "סניפט": .code, "סניפטים": .code,
        "קובץ": .file, "קבצים": .file, "מסמך": .file, "מסמכים": .file,
        "צבע": .color, "צבעים": .color
    ]

    private static let sensitiveWords: Set<String> = [
        "sensitive", "secret", "secrets", "nsfw",
        "רגיש", "רגישה", "רגישים", "רגישות", "סוד", "סודות", "סודי", "סודיים", "מוסתר", "מוסתרים"
    ]

    private static let remoteWords: Set<String> = [
        "remote", "synced",
        "מרחוק", "מסונכרן", "מסונכרנים", "מסונכרנות"
    ]

    static let numberWords: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
        "eight": 8, "nine": 9, "ten": 10, "fourteen": 14, "thirty": 30,
        "couple": 2, "few": 3, "several": 5,
        "אחד": 1, "אחת": 1, "שניים": 2, "שתיים": 2, "שני": 2, "שתי": 2,
        "שלוש": 3, "שלושה": 3, "ארבע": 4, "ארבעה": 4, "חמש": 5, "חמישה": 5,
        "שש": 6, "שישה": 6, "שבע": 7, "שבעה": 7, "שמונה": 8, "תשע": 9, "עשר": 10, "עשרה": 10
    ]

    private static let hebrewPrefixes = [
        "מה", "בה", "לה", "שה", "וה", "כש", "מש", "בש", "לש", "וכ", "ומ", "וב", "ול", "וש",
        "ה", "מ", "ל", "ב", "כ", "ש", "ו"
    ]

    /// Returns the token itself plus Hebrew prefix-stripped stems (only used for matching known lexicon words).
    static func lexiconCandidates(for token: String) -> [String] {
        let strippedNiqqud = stripHebrewNiqqud(token)
        guard containsHebrew(strippedNiqqud) else { return [strippedNiqqud] }
        var result = [strippedNiqqud]
        for prefix in hebrewPrefixes where strippedNiqqud.hasPrefix(prefix) {
            let stem = String(strippedNiqqud.dropFirst(prefix.count))
            if stem.count >= 2, !result.contains(stem) {
                result.append(stem)
            }
        }
        return result
    }

    private static func stripHebrewNiqqud(_ text: String) -> String {
        String(text.unicodeScalars.filter { !($0.value >= 0x0591 && $0.value <= 0x05C7) })
    }

    private static func containsHebrew(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.value >= 0x05D0 && $0.value <= 0x05EA }
    }

    public static let maxQuestionCharacters = 512
    public static let maxQuestionTokens = 64

    static func boundedQuestion(_ question: String) -> String {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxQuestionCharacters else { return trimmed }
        return String(trimmed.prefix(maxQuestionCharacters))
    }

    public func interpret(_ question: String, now: Date = .now, calendar: Calendar = .current) -> AskPestoQuery {
        interpret(question, now: now, calendar: calendar, preserveFillerOnly: true)
    }

    func interpret(
        _ question: String, now: Date = .now, calendar: Calendar = .current, preserveFillerOnly: Bool
    )
    -> AskPestoQuery {
        let dates = DateRangeParser(now: now, calendar: calendar)
        let trimmed = Self.boundedQuestion(question)
        let words = Array(trimmed.split(whereSeparator: { $0.isWhitespace }).prefix(Self.maxQuestionTokens))
            .map(String.init)
        var range = AskDateRange.all
        var types: [ClipboardType] = []
        var sensitiveOnly = false
        var remoteOnly = false
        var keywords: [String] = []
        let dashes: Set = ["-", "\u{2013}", "\u{2014}"]
        let tokens = words
            .map { dashes.contains($0) ? "to" : $0.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        var index = 0
        while index < words.count {
            let word = words[index]
            let lower = word.lowercased().trimmingCharacters(in: .punctuationCharacters)
            let next = index + 1 < words.count
                ? words[index + 1].lowercased().trimmingCharacters(in: .punctuationCharacters) : ""
            let start = index
            index += 1
            if let (matchedRange, used) = dates.parse(tokens, at: start) {
                range = widen(range, to: matchedRange)
                index = start + used
            } else if let (matchedRange, extraStep) = Self.matchDateRange(lower: lower, next: next) {
                range = widen(range, to: matchedRange)
                index += extraStep
            } else if let (multiType, extraStep) = Self.matchMultiWordType(lower: lower, next: next) {
                Self.appendTypes([multiType], to: &types)
                index += extraStep
            } else if let matchedTypes = Self.matchAnyTypes(lower) {
                Self.appendTypes(matchedTypes, to: &types)
            } else if Self.matchesLexicon(lower, in: Self.sensitiveWords) {
                sensitiveOnly = true
            } else if Self.matchesLexicon(lower, in: Self.remoteWords) {
                remoteOnly = true
            } else if !Self.matchesLexicon(lower, in: Self.fillers), !lower.isEmpty {
                keywords.append(word.trimmingCharacters(in: .punctuationCharacters))
            }
        }
        var joinedKeywords = keywords.joined(separator: " ")
        // Never wipe a bare filler-only word like "copy" or "paste" into an empty query when no filters matched.
        if preserveFillerOnly, joinedKeywords.isEmpty, types.isEmpty, range == .all,
           !sensitiveOnly, !remoteOnly, !trimmed.isEmpty
        {
            joinedKeywords = trimmed
        }
        return AskPestoQuery(
            keywords: joinedKeywords,
            types: types,
            range: range,
            sensitiveOnly: sensitiveOnly,
            remoteOnly: remoteOnly
        )
    }

    /// Strips only the filter words corresponding to filters active in `active` (plus fillers), so unrelated content
    /// words (e.g., `"code"` in `"images from yesterday about code"`) stay intact as keywords.
    func stripEchoedFilterWords(
        from keywords: String, matching active: AskPestoQuery, now: Date = .now, calendar: Calendar = .current
    )
    -> String {
        let dates = DateRangeParser(now: now, calendar: calendar)
        let words = Array(
            Self.boundedQuestion(keywords).split(whereSeparator: { $0.isWhitespace }).prefix(Self.maxQuestionTokens)
        ).map(String.init)
        let dashes: Set = ["-", "\u{2013}", "\u{2014}"]
        let tokens = words
            .map { dashes.contains($0) ? "to" : $0.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        var kept: [String] = []
        var index = 0
        while index < words.count {
            let step = Self.echoedFilterSkip(
                words: words, tokens: tokens, at: index, active: active, dates: dates
            )
            if step > 0 {
                index += step
            } else {
                let cleaned = words[index].trimmingCharacters(in: .punctuationCharacters)
                if !cleaned.isEmpty { kept.append(cleaned) }
                index += 1
            }
        }
        return kept.joined(separator: " ")
    }

    private static func echoedFilterSkip(
        words: [String], tokens: [String], at index: Int, active: AskPestoQuery, dates: DateRangeParser
    )
    -> Int {
        let lower = words[index].lowercased().trimmingCharacters(in: .punctuationCharacters)
        let next = index + 1 < words.count
            ? words[index + 1].lowercased().trimmingCharacters(in: .punctuationCharacters) : ""
        if active.range != .all {
            if let (_, used) = dates.parse(tokens, at: index) { return used }
            if let (_, extra) = matchDateRange(lower: lower, next: next) { return 1 + extra }
        }
        if !active.types.isEmpty {
            if let (multiType, extra) = matchMultiWordType(lower: lower, next: next),
               active.types.contains(multiType)
            { return 1 + extra }
            if let matchedTypes = matchAnyTypes(lower),
               matchedTypes.allSatisfy(active.types.contains)
            { return 1 }
        }
        if active.sensitiveOnly, matchesLexicon(lower, in: sensitiveWords) { return 1 }
        if active.remoteOnly, matchesLexicon(lower, in: remoteWords) { return 1 }
        if matchesLexicon(lower, in: fillers) { return 1 }
        return 0
    }

    private static func matchDateRange(lower: String, next: String) -> (AskDateRange, Int)? {
        if lower == "today" || lower == "tonight" {
            return (.today, 0)
        }
        if lower == "this", ["morning", "afternoon", "evening"].contains(next) {
            return (.today, 1)
        }
        if lower == "yesterday" {
            return (.yesterday, 0)
        }
        if lower == "last", next == "night" {
            return (.yesterday, 1)
        }
        if ["this", "last", "past"].contains(lower), ["week", "weeks"].contains(next) {
            return (.week, 1)
        }
        if ["this", "last", "past"].contains(lower), ["month", "months"].contains(next) {
            return (.month, 1)
        }
        if let dayCount = parseDayCount(lower), ["day", "days"].contains(next) {
            let mapped: AskDateRange = dayCount == 1 ? .yesterday : (dayCount <= 7 ? .week : .month)
            return (mapped, 1)
        }
        return matchHebrewDateRange(lower: lower, next: next)
    }

    private static func matchHebrewDateRange(lower: String, next: String) -> (AskDateRange, Int)? {
        let current = lexiconCandidates(for: lower)
        let upcoming = lexiconCandidates(for: next)
        let has = { (words: Set<String>, inList: [String]) in inList.contains { words.contains($0) } }
        let recencyModifiers: Set = ["אחרון", "אחרונה", "אחרונים", "אחרונות", "שעבר", "שעברה", "הזה", "זה"]

        if has(["היום", "הערב", "הלילה", "הבוקר"], current) {
            return (.today, 0)
        }
        if has(["אתמול", "אמש"], current) {
            return (.yesterday, 0)
        }
        if has(["שלשום", "יומיים"], current) {
            return (.week, 0)
        }
        if has(["שבוע", "שבועיים"], current) {
            let extra = has(recencyModifiers, upcoming) ? 1 : 0
            return (.week, extra)
        }
        if has(["חודש", "חודשיים"], current) {
            let extra = has(recencyModifiers, upcoming) ? 1 : 0
            return (.month, extra)
        }
        if let dayCount = parseHebrewDayCount(lower), has(["יום", "ימים"], upcoming) {
            let mapped: AskDateRange = dayCount == 1 ? .yesterday : (dayCount <= 7 ? .week : .month)
            return (mapped, 1)
        }
        return nil
    }

    private static func parseHebrewDayCount(_ token: String) -> Int? {
        for candidate in lexiconCandidates(for: token) {
            let cleaned = candidate.trimmingCharacters(in: CharacterSet(charactersIn: "-–—"))
            if let value = parseDayCount(cleaned) { return value }
        }
        if let dashIndex = token.firstIndex(of: "-") {
            let suffix = String(token[token.index(after: dashIndex)...])
            if let value = parseDayCount(suffix) { return value }
        }
        return nil
    }

    private static func matchMultiWordType(lower: String, next: String) -> (ClipboardType, Int)? {
        let current = lexiconCandidates(for: lower)
        let upcoming = lexiconCandidates(for: next)
        if current.contains(where: { $0 == "צילום" || $0 == "צילומי" }), upcoming.contains("מסך") {
            return (.image, 1)
        }
        return nil
    }

    private static func matchAnyTypes(_ token: String) -> [ClipboardType]? {
        if let slash = parseSlashTypes(token) { return slash }
        return matchType(token).map { [$0] }
    }

    private static func appendTypes(_ newTypes: [ClipboardType], to types: inout [ClipboardType]) {
        for type in newTypes where !types.contains(type) {
            types.append(type)
        }
    }

    private static func matchType(_ token: String) -> ClipboardType? {
        for candidate in lexiconCandidates(for: token) {
            if let type = types[candidate] { return type }
        }
        return nil
    }

    private static func matchesLexicon(_ token: String, in set: Set<String>) -> Bool {
        lexiconCandidates(for: token).contains { set.contains($0) }
    }

    private static func parseDayCount(_ token: String) -> Int? {
        if let n = Int(token), n > 0 { return n }
        return numberWords[token]
    }

    private static func parseSlashTypes(_ token: String) -> [ClipboardType]? {
        guard token.contains("/") else { return nil }
        let parts = token.split(separator: "/").map(String.init)
        guard !parts.isEmpty else { return nil }
        var matched: [ClipboardType] = []
        for part in parts {
            guard let type = types[part] else { return nil }
            matched.append(type)
        }
        return matched
    }

    private func widen(_ current: AskDateRange, to new: AskDateRange) -> AskDateRange {
        if current.isExact { return current }
        if new.isExact { return new }
        let order: [AskDateRange] = [.all, .today, .yesterday, .week, .month]
        return (order.firstIndex(of: new) ?? 0) > (order.firstIndex(of: current) ?? 0) ? new : current
    }
}

public struct FallbackQueryInterpreter: Sendable {
    let primary: any QueryInterpreting
    let fallback: RuleBasedQueryInterpreter

    public init(primary: any QueryInterpreting, fallback: RuleBasedQueryInterpreter = RuleBasedQueryInterpreter()) {
        self.primary = primary
        self.fallback = fallback
    }

    public func interpret(_ question: String) async -> AskPestoQuery {
        let deterministic = fallback.interpret(question)
        guard var query = try? await primary.interpret(question) else { return deterministic }
        if deterministic.range != .all {
            query.range = deterministic.range
        }
        for type in deterministic.types where !query.types.contains(type) {
            query.types.append(type)
        }
        if deterministic.sensitiveOnly { query.sensitiveOnly = true }
        if deterministic.remoteOnly { query.remoteOnly = true }
        let hasFilters = !query.types.isEmpty || query.range != .all || query.sensitiveOnly || query.remoteOnly
        let cleaned = fallback.interpret(query.keywords, preserveFillerOnly: !hasFilters).keywords
        query.keywords = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return query
    }
}
