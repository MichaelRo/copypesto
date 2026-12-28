// SPDX-License-Identifier: MIT
import Foundation

/// What a card shows of a snippet (ADR 0016): the names of what it will ask or fill in, never the tokens. Display only:
/// the stored text, the search text and what a paste writes keep them.
public enum SnippetCardText {
    /// Display token kind for unified snippet pill rendering across Mac, iOS, Keyboard, and Widgets (C9).
    public enum SegmentKind: Equatable, Sendable {
        case plain
        /// Interactive user prompt (`{{input}}`) — accent-tinted pill.
        case prompt
        /// Multiple-choice prompt (`{{choice:a|b}}`) — accent-tinted pill with `▾` affordance.
        case choice
        /// Automatic contextual fill (`{{date}}`, `{{clipboard}}`, `{{app}}`) — quieter neutral pill.
        case autoFill
        /// Optional clause delimiter or inner text cue.
        case optionalText
    }

    /// Typed display token segments for unified snippet pill rendering across Mac, iOS, Keyboard, and Widgets (C9).
    public struct Segment: Equatable, Sendable {
        public let kind: SegmentKind
        public let text: String

        public init(kind: SegmentKind, text: String) {
            self.kind = kind
            self.text = text
        }
    }

    /// A preview is cut at a length, so it can end inside a token. Shorter text ends where its author ended it.
    private static let shortestCutPreview = 200

    public static func plain(_ template: String) -> String {
        segments(template).map(\.text).joined()
    }

    /// Splits a snippet template into typed display segments (plain text, prompt chips, choice chips, auto-fill chips,
    /// and optional clauses) without ever exposing raw `{{…}}` syntax.
    public static func segments(_ template: String) -> [Segment] {
        let cleaned = withoutCutToken(template)
        let ns = cleaned as NSString
        var result: [Segment] = []
        var cursor = 0
        var optionalDepth = 0

        var skippedCursor = false
        let closingPunctuation: Set<Character> = [",", ".", "!", "?", ";", ":", ")", "]", "}"]

        func append(_ kind: SegmentKind, _ rawText: String) {
            var text = rawText
            if skippedCursor, kind == .plain || kind == .optionalText, !text.isEmpty {
                skippedCursor = false
                if let last = result.last, last.kind == .plain || last.kind == .optionalText, last.text.hasSuffix(" ") {
                    if let first = text.first, closingPunctuation.contains(first) {
                        result[result.count - 1] = Segment(kind: last.kind, text: String(last.text.dropLast()))
                    } else if text.hasPrefix(" ") {
                        text = String(text.dropFirst())
                    }
                }
            }
            guard !text.isEmpty else { return }
            if let last = result.last, last.kind == kind, kind == .plain || kind == .optionalText {
                result[result.count - 1] = Segment(kind: kind, text: last.text + text)
            } else {
                result.append(Segment(kind: kind, text: text))
            }
        }

        for token in FillInParser.highlights(in: cleaned) {
            let gap = ns.substring(with: NSRange(location: cursor, length: token.range.location - cursor))
            append(optionalDepth > 0 ? .optionalText : .plain, gap)
            cursor = token.range.upperBound
            let body = String(ns.substring(with: token.range).dropFirst(2).dropLast(2))
            if body == "/optional" {
                optionalDepth = max(0, optionalDepth - 1)
                continue
            }
            if let field = FillInParser.field(fromToken: body) {
                switch field.kind {
                case .text:
                    append(.prompt, field.label)
                case let .choice(options):
                    let joined = options.formatted(.list(type: .or, width: .standard))
                    append(.choice, joined)
                case .optional:
                    optionalDepth += 1
                }
            } else if body == "cursor" {
                skippedCursor = true
            } else {
                append(.autoFill, fillName(body))
            }
        }
        let tail = ns.substring(from: cursor)
        append(optionalDepth > 0 ? .optionalText : .plain, tail)
        return result
    }

    /// Paragraphs of typed snippet segments, splitting on blank lines (`\n\n`) just like `CardPreviewText.paragraphs`.
    public static func paragraphSegments(_ template: String) -> [[Segment]] {
        let cleaned = withoutCutToken(template)
        return CardPreviewText.paragraphs(cleaned).map { segments($0) }
    }

    /// The names are strongly emphasized, which a view may also tint.
    public static func attributed(_ template: String) -> AttributedString {
        var result = AttributedString()
        for segment in segments(template) {
            var run = AttributedString(segment.text)
            switch segment.kind {
            case .prompt, .choice, .autoFill:
                run.inlinePresentationIntent = .stronglyEmphasized
            case .plain, .optionalText:
                break
            }
            result += run
        }
        return result
    }

    /// A preview split into paragraphs is trimmed first: its last paragraph alone is too short to look cut.
    public static func withoutCutToken(_ text: String) -> String {
        guard text.count >= shortestCutPreview,
              let open = text.range(of: "{{", options: .backwards),
              !text[open.upperBound...].contains("}}"),
              !text[open.upperBound...].contains(where: \.isNewline) else { return text }
        return String(text[..<open.lowerBound])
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
