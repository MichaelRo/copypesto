// SPDX-License-Identifier: MIT
import Foundation

/// What a save did to a clip being a snippet (ADR 0016): a pinned clip is a snippet while its text holds `{{`.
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

/// How the clip editor treats a snippet's text (ADR 0016): `{name}` turned into questions before a save, Make Question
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
        let needsLeadingSpace: Bool = {
            guard selection.length == 0, selection.location > 0 else { return false }
            let previous = ns.character(at: selection.location - 1)
            // A UTF-16 low surrogate belongs to a non-BMP character (e.g. emoji); no Unicode whitespace lives outside
            // the BMP, so a leading space is always appropriate.
            guard let scalar = UnicodeScalar(previous) else { return true }
            return !scalar.properties.isWhitespace
        }()
        let prefix = needsLeadingSpace ? " " : ""
        let token = prefix + field.token
        let made = ns.replacingCharacters(in: selection, with: token)
        let nameStart = selection.location + (prefix as NSString).length + ("{{input:" as NSString).length
        return QuestionInsertion(
            text: made, nameRange: NSRange(location: nameStart, length: (field.label as NSString).length)
        )
    }

    /// When Return is pressed while naming or editing inside a `{{...}}` token, returns the UTF-16 offset right after
    /// `}}` so Return finishes naming instead of inserting a newline that breaks the single-line token (B32). Whole-
    /// document or multi-token selections that completely enclose the token are left alone so Return replaces them.
    public static func tokenExitLocation(for selection: NSRange, in text: String) -> Int? {
        guard selection.location != NSNotFound else { return nil }
        let selectionEnd = NSMaxRange(selection)
        for token in FillInParser.highlights(in: text) {
            let start = token.range.location
            let end = NSMaxRange(token.range)
            if selection.length == 0 {
                if selection.location > start, selection.location < end {
                    return end
                }
            } else {
                let strictlyEncloses = selection.location <= start && selectionEnd >= end
                if !strictlyEncloses, NSIntersectionRange(token.range, selection).length > 0 {
                    return end
                }
            }
        }
        return nil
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
