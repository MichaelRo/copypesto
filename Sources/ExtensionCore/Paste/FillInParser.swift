// SPDX-License-Identifier: MIT
import Foundation

/// Reads the fill-in tokens of a snippet (`docs/design/snippets-and-suggestions.md`, ADR 0016). A malformed token is
/// not a field and pastes as typed.
public enum FillInParser {
    public static let maxLabelLength = 60

    private static let tokenRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\{\{((?:(?!\}\}|\{\{)[^\n])+)\}\}"#
    )
    private static let attributeRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(\w+)="((?:[^"\\]|\\.)*)"|(\w+)"#
    )
    private static let attributeStart: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\s+(?:default=|options=|multiline(?:\s|$))"#
    )
    private static let candidateVariableRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\{\{([A-Za-z_][A-Za-z0-9 _-]{0,59})\}\}|(?<!\{)\{([A-Za-z_][A-Za-z0-9 _-]{0,59})\}(?!\})"#
    )

    public struct DetectedVariable: Equatable, Identifiable, Sendable {
        public let rawToken: String
        public let label: String
        public let isFill: Bool

        public var id: String {
            rawToken
        }

        public var replacementToken: String {
            isFill ? "{{\(label)}}" : SnippetField(label: label, kind: .text(multiline: false), defaultValue: nil).token
        }
    }

    /// Simple `{variable}` or bare `{{variable}}` placeholders in `text` that can be turned into Pesto questions or
    /// fills with one click.
    public static func detectedVariables(in text: String) -> [DetectedVariable] {
        guard text.contains("{"), let regex = candidateVariableRegex else { return [] }
        let ns = text as NSString
        var seen = Set<String>()
        var result: [DetectedVariable] = []
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let rawToken = ns.substring(with: match.range)
            let isDoubleBrace = match.range(at: 1).location != NSNotFound
            let rawBody = ns.substring(with: isDoubleBrace ? match.range(at: 1) : match.range(at: 2))
            let label = rawBody.trimmingCharacters(in: .whitespaces)
            guard validLabel(label), label != "selected text" else { continue }
            if isDoubleBrace {
                if TemplateExpander.isFill(rawBody) || field(fromToken: rawBody) != nil || rawBody == "/optional" {
                    continue
                }
            }
            if seen.insert(rawToken).inserted {
                result.append(DetectedVariable(
                    rawToken: rawToken,
                    label: label,
                    isFill: TemplateExpander.isFill(label)
                ))
            }
        }
        return result
    }

    public static func convertingVariable(_ variable: DetectedVariable, in text: String) -> String {
        if variable.rawToken.hasPrefix("{{") {
            return text.replacingOccurrences(of: variable.rawToken, with: variable.replacementToken)
        }
        let escaped = NSRegularExpression.escapedPattern(for: variable.rawToken)
        guard let regex = try? NSRegularExpression(pattern: #"(?<!\{)"# + escaped + #"(?!\})"#) else {
            return text
        }
        let range = NSRange(location: 0, length: (text as NSString).length)
        let template = NSRegularExpression.escapedTemplate(for: variable.replacementToken)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }

    public static func convertingAllVariables(in text: String) -> String {
        detectedVariables(in: text).reduce(text) { current, variable in
            convertingVariable(variable, in: current)
        }
    }

    /// The fields a snippet asks for, in order of first appearance, each label once.
    public static func fields(in text: String) -> [SnippetField] {
        guard text.contains("{{"), let regex = tokenRegex else { return [] }
        let ns = text as NSString
        var seen = Set<String>()
        var result: [SnippetField] = []
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let field = field(fromToken: ns.substring(with: match.range(at: 1))) else { continue }
            if field.kind == .optional, !hasClosingTag(after: match.range, in: ns) { continue }
            if seen.insert(field.label).inserted { result.append(field) }
        }
        return result
    }

    public static let fieldStart = "\u{E000}"
    public static let fieldSeparator = "\u{E001}"
    public static let fieldEnd = "\u{E002}"
    public static let optionalOpen = "\u{E003}"
    public static let optionalOpenEnd = "\u{E004}"
    public static let optionalClose = "\u{E005}"

    /// The text with each fill-in and `{{app}}` swapped for a marker the preview can read back, so the rest of the
    /// template is expanded as usual and the fields stay visible. Markers use private-use characters.
    public static func markingFields(in text: String) -> String {
        guard let regex = tokenRegex else { return text }
        let ns = text as NSString
        var result = ""
        var cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let body = ns.substring(with: match.range(at: 1))
            var marker: String?
            if body == "app" || body == "clipboard" || body == "selection" {
                marker = fieldStart + "context" + fieldSeparator + body + fieldSeparator + fieldEnd
            } else if body == "/optional" {
                marker = optionalClose
            } else if let field = field(fromToken: body) {
                switch field.kind {
                case .text:
                    marker = fieldStart + "input" + fieldSeparator + field.label + fieldSeparator
                        + (field.defaultValue ?? "") + fieldEnd
                case let .choice(options):
                    marker = fieldStart + "choice" + fieldSeparator + field.label + fieldSeparator
                        + options.joined(separator: " / ") + fieldEnd
                case .optional:
                    marker = optionalOpen + field.label + optionalOpenEnd
                }
            }
            guard let marker else { continue }
            result += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor)) + marker
            cursor = match.range.upperBound
        }
        return result + ns.substring(from: cursor)
    }

    /// The text with every use of the field `label` renamed, or nil when the new name is empty, too long, holds braces,
    /// quotes or a pipe, is already another field's, or the field is not there.
    public static func renaming(_ label: String, to newLabel: String, in text: String) -> String? {
        let name = newLabel.trimmingCharacters(in: .whitespaces)
        let all = fields(in: text)
        guard all.contains(where: { $0.label == label }), validLabel(name),
              !name.contains(where: { "{}\"|".contains($0) }),
              name == label || !all.contains(where: { $0.label == name }),
              let regex = tokenRegex else { return nil }
        let ns = text as NSString
        var result = ""
        var cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let body = ns.substring(with: match.range(at: 1))
            guard let field = field(fromToken: body), field.label == label,
                  let prefix = ["input:", "choice:", "optional:"].first(where: { body.hasPrefix($0 + label) }) else
            {
                continue
            }
            result += ns.substring(with: NSRange(location: cursor, length: match.range(at: 1).location - cursor))
            result += prefix + name + body.dropFirst(prefix.count + label.count)
            cursor = match.range(at: 1).upperBound
        }
        return result + ns.substring(from: cursor)
    }

    /// The text with every use of the question `label` changed to `field` (its default, options or kind), or nil when
    /// the question is not there.
    public static func updating(_ label: String, to field: SnippetField, in text: String) -> String? {
        guard fields(in: text).contains(where: { $0.label == label }) else { return nil }
        if field.kind == .optional { return field.label == label ? text : renaming(label, to: field.label, in: text) }
        return rewritingTokens(in: text) { current in
            guard current.label == label, current.kind != .optional else { return .keep }
            return .replace(field.token)
        }
    }

    /// The text without the question `label`: its tokens are removed, and for an optional section the two tags go and
    /// the text between them stays.
    public static func removing(_ label: String, from text: String) -> String? {
        guard fields(in: text).contains(where: { $0.label == label }) else { return nil }
        var open: [String] = []
        return rewritingTokens(in: text, includeClosers: true) { current in
            if current.isCloser {
                let closed = open.popLast()
                return closed == label ? .replace("") : .keep
            }
            if current.kind == .optional {
                open.append(current.label)
                return current.label == label ? .replace("") : .keep
            }
            return current.label == label ? .replace("") : .keep
        }
    }

    public struct Highlight: Equatable, Sendable {
        public let range: NSRange
        public let kind: FillInHighlightKind
        public let label: String
    }

    /// Where the tokens are and what each is: a question the paste asks, or a fill from the Mac. Unknown tokens are
    /// left out, since they paste as typed.
    public static func highlights(in text: String) -> [Highlight] {
        guard let regex = tokenRegex else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            let body = ns.substring(with: match.range(at: 1))
            if body == "/optional" { return Highlight(range: match.range, kind: .question, label: "") }
            if let field = field(fromToken: body) {
                return Highlight(range: match.range, kind: .question, label: field.label)
            }
            return TemplateExpander.isFill(body) ? Highlight(range: match.range, kind: .fill, label: body) : nil
        }
    }

    private struct TokenView {
        let label: String
        let kind: SnippetField.Kind
        let isCloser: Bool
    }

    private enum Rewrite {
        case keep
        case replace(String)
    }

    private static func rewritingTokens(
        in text: String, includeClosers: Bool = false, _ decide: (TokenView) -> Rewrite
    )
    -> String? {
        guard let regex = tokenRegex else { return nil }
        let ns = text as NSString
        var result = ""
        var cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let body = ns.substring(with: match.range(at: 1))
            let view: TokenView
            if body == "/optional" {
                guard includeClosers else { continue }
                view = TokenView(label: "", kind: .optional, isCloser: true)
            } else if let field = field(fromToken: body) {
                view = TokenView(label: field.label, kind: field.kind, isCloser: false)
            } else {
                continue
            }
            guard case let .replace(replacement) = decide(view) else { continue }
            result += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor)) + replacement
            cursor = match.range.upperBound
        }
        return result + ns.substring(from: cursor)
    }

    /// The fields of several snippets together, each label once, so a stack asks everything up front.
    public static func fields(inAll texts: [String]) -> [SnippetField] {
        var seen = Set<String>()
        return texts.flatMap { fields(in: $0) }.filter { seen.insert($0.label).inserted }
    }

    /// Whether pasting `text` has to ask the person anything: a `{{app}}` or a date fills itself in.
    public static func needsPrompt(_ text: String) -> Bool {
        !fields(in: text).isEmpty
    }

    static func field(fromToken body: String) -> SnippetField? {
        if body.hasPrefix("input:") { return inputField(String(body.dropFirst(6))) }
        if body.hasPrefix("choice:") { return choiceField(String(body.dropFirst(7))) }
        if body.hasPrefix("optional:") {
            let label = body.dropFirst(9).trimmingCharacters(in: .whitespaces)
            return validLabel(label) ? SnippetField(label: label, kind: .optional, defaultValue: nil) : nil
        }
        return nil
    }

    private static func inputField(_ rest: String) -> SnippetField? {
        let (label, attributes) = split(rest)
        guard validLabel(label) else { return nil }
        return SnippetField(
            label: label,
            kind: .text(multiline: attributes.flags.contains("multiline")),
            defaultValue: attributes.values["default"]
        )
    }

    private static func choiceField(_ rest: String) -> SnippetField? {
        let (label, attributes) = split(rest)
        guard validLabel(label), let raw = attributes.values["options"] else { return nil }
        let options = raw.split(separator: "|", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let first = options.first else { return nil }
        let chosen = attributes.values["default"].flatMap { options.contains($0) ? $0 : nil } ?? first
        return SnippetField(label: label, kind: .choice(options), defaultValue: chosen)
    }

    private static func validLabel(_ label: String) -> Bool {
        !label.isEmpty && label.count <= maxLabelLength
    }

    private static func split(_ rest: String) -> (label: String, attributes: (
        values: [String: String],
        flags: Set<String>
    )) {
        let ns = rest as NSString
        let full = NSRange(location: 0, length: ns.length)
        let boundary = attributeStart?.firstMatch(in: rest, range: full)?.range.location ?? ns.length
        let label = ns.substring(to: boundary).trimmingCharacters(in: .whitespaces)
        let attributeText = ns.substring(from: boundary)
        var values: [String: String] = [:]
        var flags = Set<String>()
        let attributeNS = attributeText as NSString
        for match in attributeRegex?.matches(
            in: attributeText,
            range: NSRange(location: 0, length: attributeNS.length)
        ) ?? [] {
            if match.range(at: 1).location != NSNotFound {
                let value = attributeNS.substring(with: match.range(at: 2))
                values[attributeNS.substring(with: match.range(at: 1))] = unescaped(value)
            } else {
                flags.insert(attributeNS.substring(with: match.range(at: 3)))
            }
        }
        return (label, (values, flags))
    }

    private static func unescaped(_ value: String) -> String {
        value.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
    }

    private static func hasClosingTag(after range: NSRange, in text: NSString) -> Bool {
        let tail = NSRange(location: range.upperBound, length: text.length - range.upperBound)
        return text.range(of: "{{/optional}}", range: tail).location != NSNotFound
    }
}

/// What a token in a snippet's text is: a question asked at paste time, or a fill Pesto makes by itself.
public enum FillInHighlightKind: Equatable, Sendable {
    case question, fill
}
