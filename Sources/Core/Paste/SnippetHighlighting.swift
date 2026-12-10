// SPDX-License-Identifier: MIT
import Foundation

/// How a snippet's text is drawn where it is typed (ADR 0120): questions in the accent, fills quiet, and the body of an
/// optional section dimmed, so the text shows what pasting it will ask without a preview.
public enum SnippetHighlighting {
    public enum Style: Equatable, Sendable {
        case question
        case fill
        case optionalBody
    }

    public struct Span: Equatable, Sendable {
        public let range: NSRange
        public let style: Style
    }

    private static let optionalSection = try? NSRegularExpression(
        pattern: #"\{\{optional:[^}\n]*\}\}([\s\S]*?)\{\{/optional\}\}"#
    )

    /// Optional bodies first, then the tokens, so a token inside an optional section keeps its own style when the
    /// spans are applied in order.
    public static func spans(in text: String) -> [Span] {
        let whole = NSRange(location: 0, length: (text as NSString).length)
        let bodies = (optionalSection?.matches(in: text, range: whole) ?? []).map {
            Span(range: $0.range(at: 1), style: .optionalBody)
        }
        let tokens = FillInParser.highlights(in: text).map { highlight in
            Span(range: highlight.range, style: highlight.kind == .question ? .question : .fill)
        }
        return bodies + tokens
    }
}
