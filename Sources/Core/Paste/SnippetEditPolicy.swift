// SPDX-License-Identifier: MIT
import Foundation

/// What a save did to a clip being a snippet (ADR 0119): a pinned clip is a snippet while its text holds `{{`.
public enum SnippetChange: Equatable, Sendable {
    case notSnippet
    case stillSnippet
    case becameSnippet
    case noLongerSnippet
}

/// A question put into a snippet's text, and where its name sits so the editor can select it for renaming.
public struct QuestionInsertion: Equatable, Sendable {
    public let text: String
    public let nameRange: NSRange
}

/// How the clip editor treats a snippet's text (ADR 0119): `{name}` turned into questions before a save, Make Question
/// on a selection, whether the questions section shows, and what a save did to being a snippet.
public enum SnippetEditPolicy {
    /// `{name}` becomes a question, but only while the text has no real token: once it does, other braces (JSON, code)
    /// are the person's text.
    public static func prepared(_ text: String) -> String {
        guard SnippetDraft.evaluate(text) != .ready, !FillInParser.detectedVariables(in: text).isEmpty else {
            return text
        }
        return FillInParser.convertingAllVariables(in: text)
    }

    public static func showsQuestions(_ text: String) -> Bool {
        !FillInParser.highlights(in: text).isEmpty
    }

    public static func change(from old: String, to new: String) -> SnippetChange {
        switch (holdsPlaceholder(old), holdsPlaceholder(new)) {
        case (false, false): .notSnippet
        case (true, true): .stillSnippet
        case (false, true): .becameSnippet
        case (true, false): .noLongerSnippet
        }
    }

    /// The selection turned into a text question, its words kept as the default when they fit on one line (a token is
    /// one line). It is named `name` (the on-device model's, when it answered), else for the kind of value selected,
    /// else `fallbackName`, numbered when the text already asks that name. Nil when nothing can name it or the
    /// selection touches a token, so tokens never nest.
    public static func makingQuestion(
        in text: String, selection: NSRange, name: String? = nil, fallbackName: String? = nil
    )
    -> QuestionInsertion? {
        let ns = text as NSString
        guard selection.location != NSNotFound, NSMaxRange(selection) <= ns.length else { return nil }
        let selected = ns.substring(with: selection)
        guard !selected.contains("{{"), !selected.contains("}}"), !touchesToken(selection, in: text) else { return nil }
        let words = selected.trimmingCharacters(in: .whitespacesAndNewlines)
        let isLine = !words.isEmpty && !words.contains(where: \.isNewline)
        let multiline = words.contains(where: \.isNewline)
        let taken = FillInParser.fields(in: text).map(\.label)
        let candidates = [name, isLine ? QuestionNaming.kindName(for: words) : nil, fallbackName]
            .compactMap { $0?.trimmed }.filter { !$0.isEmpty }
        let field = candidates.lazy.map { label in
            SnippetField(
                label: QuestionNaming.unique(label, among: taken), kind: .text(multiline: multiline),
                defaultValue: isLine ? words : nil
            )
        }
        .first { FillInParser.fields(in: $0.token).first == $0 }
        guard let field else { return nil }
        let token = field.token
        let made = ns.replacingCharacters(in: selection, with: token)
        let nameStart = selection.location + ("{{input:" as NSString).length
        return QuestionInsertion(
            text: made, nameRange: NSRange(location: nameStart, length: (field.label as NSString).length)
        )
    }

    private static func holdsPlaceholder(_ text: String) -> Bool {
        text.contains("{{")
    }

    private static func touchesToken(_ selection: NSRange, in text: String) -> Bool {
        FillInParser.highlights(in: text).contains { token in
            let inside = selection.location > token.range.location && selection.location < NSMaxRange(token.range)
            return NSIntersectionRange(token.range, selection).length > 0 || inside
        }
    }
}

private extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
