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
            You turn a question about someone's clipboard history into search filters in any language (including \
            English and Hebrew). Put only exact content words from the user's input that should appear inside the \
            clip into keywords; never invent synonyms or substitute words such as "Clipboard". Leave out filler, \
            action verbs (such as copied, took, saved, sent, or their translations), and any clip-kind or date words \
            (such as images, links, last week, or their translations like תמונות or מהשבוע האחרון). Only set kinds \
            when the user explicitly asks for a clip kind.
            """
        )
        let response = try await session.respond(to: question, generating: ParsedQuestion.self)
        let deterministic = RuleBasedQueryInterpreter().interpret(question)
        return Self.ground(response.content.query, against: question, deterministic: deterministic)
        #else
        throw AppleIntelligenceClient.ClientError.unavailable
        #endif
    }

    /// Guards an on-device LLM result against ungrounded hallucinations (e.g. turning `"copy"` into `"Clipboard"` or
    /// inventing a `Text` type filter on a bare word). Drops any LLM keyword not grounded in the user's words, drops
    /// invented type filters on single non-type words, and falls back to the literal input when no filters apply.
    public static func ground(
        _ llmQuery: AskPestoQuery,
        against question: String,
        deterministic: AskPestoQuery
    )
    -> AskPestoQuery {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let sourceWords = Self.normalizedWords(trimmed)
        var grounded = llmQuery

        // Never allow the model to invent a type filter for a single bare word that isn't a type word (e.g. "copy").
        if sourceWords.count <= 1, deterministic.types.isEmpty {
            grounded.types = []
        }

        // Keep only LLM keywords that actually appear (or share a 3+ char stem) in the user's own question.
        let keptWords = llmQuery.keywords
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { Self.isWordGrounded($0, in: sourceWords) }
        grounded.keywords = keptWords.joined(separator: " ")

        if deterministic.range != .all { grounded.range = deterministic.range }
        for type in deterministic.types where !grounded.types.contains(type) {
            grounded.types.append(type)
        }
        if deterministic.sensitiveOnly { grounded.sensitiveOnly = true }
        if deterministic.remoteOnly { grounded.remoteOnly = true }

        // Strip deterministic type/date/filler words (including Hebrew) echoed by the model once filters matched.
        if grounded.hasFilters, !grounded.keywords.isEmpty {
            grounded.keywords = RuleBasedQueryInterpreter()
                .interpret(grounded.keywords, preserveFillerOnly: false)
                .keywords
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // If grounding removed hallucinated words/filters and left nothing, keep the user's literal input.
        if grounded.keywords.isEmpty, !grounded.hasFilters, !trimmed.isEmpty {
            grounded.keywords = trimmed
        }
        return grounded
    }

    private static func normalizedWords(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace)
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
    @Guide(description: "Exact words from the user's input that the clip should contain. Empty if none.")
    var keywords: String
    @Guide(
        description: "Kinds of clip explicitly asked for: any of text, url, image, file, color, code. Empty if none."
    ) var kinds: [String]
    @Guide(
        description: "How far back to look: all, today, yesterday, week (last 7 days) or month (last 30 days)."
    ) var range: String
    @Guide(description: "True only if the user explicitly asked for sensitive, secret, or hidden clips.")
    var sensitive: Bool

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
        return AskPestoQuery(
            keywords: keywords,
            types: kinds.compactMap { ClipboardType(rawValue: $0.lowercased()) },
            range: resolvedRange,
            sensitiveOnly: sensitive
        )
    }
}
#endif
