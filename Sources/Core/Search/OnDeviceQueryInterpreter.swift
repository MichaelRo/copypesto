// SPDX-License-Identifier: MIT
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

public struct OnDeviceQueryInterpreter: QueryInterpreting {
    public init() {}

    public static var isAvailable: Bool {
        #if canImport(FoundationModels)
        AIAvailability.current.isAvailable
        #else
        return false
        #endif
    }

    public func interpret(_ question: String) async throws -> AskPestoQuery {
        #if canImport(FoundationModels)
        guard #available(macOS 26, iOS 26, *) else { throw AppleIntelligenceClient.ClientError.unavailable }
        let session = LanguageModelSession(
            model: .default,
            instructions: """
            You turn a question about someone's clipboard history into search filters in whatever language the user \
            writes. First decide the clip kinds, date range, and sensitivity filter. Then list the exact words from \
            the user's input that expressed those filters or generic capture verbs (such as copied, saved, took, sent, \
            or their equivalents in the user's language) in filterWords. Finally put only the remaining exact content \
            words from the user's input that should appear inside the clip into keywords; never invent synonyms or \
            substitute words such as "Clipboard", and never repeat any word from filterWords in keywords. Only set \
            kinds when the user explicitly asks for a clip kind.
            """
        )
        let bounded = RuleBasedQueryInterpreter.boundedQuestion(question)
        let response = try await session.respond(to: bounded, generating: ParsedQuestion.self)
        let deterministic = RuleBasedQueryInterpreter().interpret(bounded)
        return Self.ground(
            response.content.query,
            against: bounded,
            deterministic: deterministic,
            filterWords: response.content.filterWords
        )
        #else
        throw AppleIntelligenceClient.ClientError.unavailable
        #endif
    }

    /// Guards an on-device LLM result against ungrounded hallucinations (e.g. turning `"copy"` into `"Clipboard"` or
    /// inventing a `Text` type filter on a bare word). Drops any LLM keyword not grounded in the user's words, drops
    /// invented type filters on single non-type words, strips model-identified `filterWords` (in any language) when
    /// filters are active, and falls back to the literal input when no filters apply.
    public static func ground(
        _ llmQuery: AskPestoQuery,
        against question: String,
        deterministic: AskPestoQuery,
        filterWords: [String] = []
    )
    -> AskPestoQuery {
        let trimmed = RuleBasedQueryInterpreter.boundedQuestion(question)
        let sourceWords = Self.normalizedWords(trimmed)
        var grounded = llmQuery

        // Never allow the model to invent a `.text` type filter for a single bare word that isn't a type word (e.g.
        // "copy" -> `.text`). Non-`.text` single-word types (e.g. "תמונות" or "imágenes" -> `.image`) stay intact.
        if sourceWords.count <= 1, deterministic.types.isEmpty, grounded.types == [.text] {
            grounded.types = []
        }

        // Keep only LLM keywords that actually appear (or share a 3+ char stem) in the user's own question.
        let keptWords = RuleBasedQueryInterpreter.boundedQuestion(llmQuery.keywords)
            .split(whereSeparator: \.isWhitespace)
            .prefix(RuleBasedQueryInterpreter.maxQuestionTokens)
            .map(String.init)
            .filter { Self.isWordGrounded($0, in: sourceWords) }
        grounded.keywords = keptWords.joined(separator: " ")

        if deterministic.range != .all { grounded.range = deterministic.range }
        for type in deterministic.types where !grounded.types.contains(type) {
            grounded.types.append(type)
        }
        if deterministic.sensitiveOnly { grounded.sensitiveOnly = true }
        if deterministic.remoteOnly { grounded.remoteOnly = true }

        // Strip echoed filter words (model-identified in any language, plus deterministic English active filters),
        // preserving unrelated content words like "code" in "images from yesterday about code".
        if grounded.hasFilters, !grounded.keywords.isEmpty {
            let echoed = Self.foldedTokens(in: filterWords)
            let withoutModelEchoes = grounded.keywords
                .split(whereSeparator: \.isWhitespace)
                .prefix(RuleBasedQueryInterpreter.maxQuestionTokens)
                .map(String.init)
                .filter { !Self.isEchoedFilterWord($0, in: echoed) }
                .joined(separator: " ")
            grounded.keywords = RuleBasedQueryInterpreter()
                .stripEchoedFilterWords(from: withoutModelEchoes, matching: grounded)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // If grounding removed hallucinated words/filters and left nothing, keep the user's literal input.
        if grounded.keywords.isEmpty, !grounded.hasFilters, !trimmed.isEmpty {
            grounded.keywords = trimmed
        }
        return grounded
    }

    private static func foldedTokens(in phrases: [String]) -> Set<String> {
        var result: Set<String> = []
        var inspected = 0
        for phrase in phrases.prefix(RuleBasedQueryInterpreter.maxQuestionTokens) {
            let bounded = RuleBasedQueryInterpreter.boundedQuestion(phrase)
            for word in bounded.split(whereSeparator: \.isWhitespace) {
                for piece in Self.splitSubtokens(String(word)) {
                    inspected += 1
                    result.insert(piece)
                    if inspected >= RuleBasedQueryInterpreter.maxQuestionTokens
                        || result.count >= RuleBasedQueryInterpreter.maxQuestionTokens
                    {
                        return result
                    }
                }
            }
        }
        return result
    }

    private static func splitSubtokens(_ raw: String) -> [String] {
        raw.split { $0 == "'" || $0 == "\u{2019}" }
            .map { Self.fold(String($0).trimmingCharacters(in: .punctuationCharacters)) }
            .filter { !$0.isEmpty }
    }

    private static func isEchoedFilterWord(_ word: String, in echoed: Set<String>) -> Bool {
        let whole = Self.fold(word.trimmingCharacters(in: .punctuationCharacters))
        guard !whole.isEmpty else { return true }
        guard !echoed.isEmpty else { return false }
        if echoed.contains(whole) { return true }
        let pieces = Self.splitSubtokens(word)
        let significant = pieces.filter { $0.count >= 2 }
        let targets = significant.isEmpty ? pieces : significant
        return !targets.isEmpty && targets.allSatisfy { piece in
            echoed.contains { filter in
                if piece == filter { return true }
                // For non-ASCII scripts with attached proclitic prefixes (e.g. Hebrew "מהשבוע" vs lemma "שבוע"),
                // allow a bounded 1-2 char suffix match when both tokens are at least 4 characters. Never apply
                // substring matching to ASCII words ("all" must never strip "install", "code" must never strip
                // "decode").
                guard !piece.allSatisfy(\.isASCII), !filter.allSatisfy(\.isASCII),
                      min(piece.count, filter.count) >= 4,
                      abs(piece.count - filter.count) <= 2 else { return false }
                return piece.hasSuffix(filter) || filter.hasSuffix(piece)
            }
        }
    }

    private static func normalizedWords(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace)
            .prefix(RuleBasedQueryInterpreter.maxQuestionTokens)
            .map { Self.fold(String($0).trimmingCharacters(in: .punctuationCharacters)) }
            .filter { !$0.isEmpty }
    }

    private static func isWordGrounded(_ candidate: String, in sourceWords: [String]) -> Bool {
        let folded = Self.fold(candidate.trimmingCharacters(in: .punctuationCharacters))
        guard !folded.isEmpty else { return false }
        return sourceWords.contains { source in
            source == folded
                || (folded.count >= 3 && source.hasPrefix(folded))
                || (source.count >= 3 && folded.hasPrefix(source))
        }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

#if canImport(FoundationModels)
@available(macOS 26, iOS 26, *)
@Generable
private struct ParsedQuestion {
    @Guide(
        description: "Kinds of clip explicitly asked for: any of text, url, image, file, color, code. Empty if none."
    ) var kinds: [String]
    @Guide(
        description: "How far back to look: all, today, yesterday, week (last 7 days) or month (last 30 days)."
    ) var range: String
    @Guide(description: "True only if the user explicitly asked for sensitive, secret, or hidden clips.")
    var sensitive: Bool
    @Guide(
        description: "Exact words from the user's input, in any language, that expressed the filters above or "
            + "capture verbs. Empty if none."
    ) var filterWords: [String]
    @Guide(
        description: "Remaining exact content words from the user's input that should appear inside the clip, "
            + "excluding filterWords. Empty if none."
    ) var keywords: String

    var query: AskPestoQuery {
        let lower = range.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedRange: AskDateRange = if let direct = SearchDateFilter.preset(named: lower) {
            direct
        } else if lower.contains("yesterday") {
            .yesterday
        } else if lower.contains("today") {
            .today
        } else if lower.contains("week") || lower.contains("7") {
            .week
        } else if lower.contains("month") || lower.contains("30") {
            .month
        } else {
            .all
        }
        var seenTypes: Set<ClipboardType> = []
        let dedupedTypes = kinds
            .prefix(RuleBasedQueryInterpreter.maxQuestionTokens)
            .compactMap { ClipboardType(rawValue: $0.lowercased()) }
            .filter { seenTypes.insert($0).inserted }
        return AskPestoQuery(
            keywords: RuleBasedQueryInterpreter.boundedQuestion(keywords),
            types: dedupedTypes,
            range: resolvedRange,
            sensitiveOnly: sensitive
        )
    }
}
#endif
