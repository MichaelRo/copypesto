// SPDX-License-Identifier: MIT
import Foundation

/// What a card shows of a snippet (ADR 0016): the names of what it will ask or fill in, never the tokens. Display only:
/// the stored text, the search text and what a paste writes keep them.
public enum SnippetCardText {
    /// A preview is cut at a length, so it can end inside a token. Shorter text ends where its author ended it.
    private static let shortestCutPreview = 200

    public static func plain(_ template: String) -> String {
        String(attributed(template).characters)
    }

    /// The names are strongly emphasized, which a view may also tint.
    public static func attributed(_ template: String) -> AttributedString {
        let ns = withoutCutToken(template) as NSString
        var result = AttributedString()
        var cursor = 0
        for token in FillInParser.highlights(in: ns as String) {
            result += AttributedString(ns.substring(with: NSRange(
                location: cursor, length: token.range.location - cursor
            )))
            cursor = token.range.upperBound
            let body = ns.substring(with: token.range).dropFirst(2).dropLast(2)
            guard let name = name(ofToken: String(body)) else { continue }
            var run = AttributedString(name)
            run.inlinePresentationIntent = .stronglyEmphasized
            result += run
        }
        return result + AttributedString(ns.substring(from: cursor))
    }

    /// A preview split into paragraphs is trimmed first: its last paragraph alone is too short to look cut.
    public static func withoutCutToken(_ text: String) -> String {
        guard text.count >= shortestCutPreview,
              let open = text.range(of: "{{", options: .backwards),
              !text[open.upperBound...].contains("}}"),
              !text[open.upperBound...].contains(where: \.isNewline) else { return text }
        return String(text[..<open.lowerBound])
    }

    /// Nil for a token that puts nothing on the page: the caret and the ends of an optional section.
    private static func name(ofToken body: String) -> String? {
        if let field = FillInParser.field(fromToken: body) {
            switch field.kind {
            case .text: return field.label
            case let .choice(options): return options.formatted(.list(type: .or, width: .standard))
            case .optional: return nil
            }
        }
        return ["cursor", "/optional"].contains(body) ? nil : fillName(body)
    }

    private static func fillName(_ token: String) -> String {
        switch token {
        case "time": String(localized: "time")
        case "datetime": String(localized: "date and time")
        case "weekday": String(localized: "weekday")
        case "clipboard": String(localized: "clipboard")
        case "selection": String(localized: "selected text")
        case "app": String(localized: "app name")
        case "uuid": String(localized: "new ID")
        default: String(localized: "date")
        }
    }
}

public extension WidgetClip {
    /// The clip's words as a tile draws them and VoiceOver reads them: a pinned clip with tokens is a snippet.
    var shownText: String {
        isPinned && TemplateExpander.containsPlaceholders(text) ? SnippetCardText.plain(text) : text
    }
}

public extension ClipboardItem {
    /// The clip's text as its card shows it and VoiceOver reads it: a snippet by its names.
    var cardText: String {
        isTemplate ? SnippetCardText.plain(gridPreview) : gridPreview
    }
}
