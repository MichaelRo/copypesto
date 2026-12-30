// SPDX-License-Identifier: MIT
import Foundation

/// Leaf-safe syntactic check for Pesto snippet placeholder tokens (`{{date}}`, `{{Name default="..."}}`,
/// `{{optional:Label}}`, etc.) so pinning workflow/template expressions like `{{Function.JQ({"n": 5}, ".n + 1")}}`
/// never hijacks them as Pesto Snippets.
public enum SnippetSyntax {
    private static let builtInFills: Set<String> = [
        "date", "time", "datetime", "day", "month", "year", "clipboard", "app", "uuid", "/optional"
    ]
    private static let dateOffsetRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^date[+-]\d{1,4}d$"#, options: [.caseInsensitive]
    )
    private static let tokenRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\{\{((?:(?!\}\}|\{\{)[^\n])+)\}\}"#
    )
    private static let attributeStartRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\s+(?:default=|options=|multiline(?:\s|$))"#
    )
    private static let maxLabelLength = 60

    /// True when `text` contains at least one syntactically valid Pesto snippet fill or question token.
    public static func containsValidPlaceholder(in text: String) -> Bool {
        guard text.contains("{{"), text.contains("}}"), let regex = tokenRegex else { return false }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            let body = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
            if isValidTokenBody(body) { return true }
        }
        return false
    }

    private static func isValidTokenBody(_ body: String) -> Bool {
        guard !body.isEmpty else { return false }
        let lower = body.lowercased()
        if builtInFills.contains(lower) { return true }
        if let dateRegex = dateOffsetRegex,
           dateRegex.firstMatch(in: body, range: NSRange(location: 0, length: (body as NSString).length)) != nil
        {
            return true
        }
        if lower.hasPrefix("optional:") {
            let label = String(body.dropFirst("optional:".count)).trimmingCharacters(in: .whitespaces)
            return isValidLabel(label)
        }
        var candidate = body
        for prefix in ["input:", "choice:"] where candidate.lowercased().hasPrefix(prefix) {
            candidate = String(candidate.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        let label: String = if let attrRegex = attributeStartRegex,
                               let attrMatch = attrRegex.firstMatch(
                                   in: candidate, range: NSRange(location: 0, length: (candidate as NSString).length)
                               ),
                               let range = Range(attrMatch.range, in: candidate)
        {
            String(candidate[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        } else {
            candidate
        }
        return isValidLabel(label)
    }

    private static func isValidLabel(_ label: String) -> Bool {
        guard !label.isEmpty, label.count <= maxLabelLength else { return false }
        // Reject code/expression tokens such as `Function.JQ({"n": 5}, ".n + 1")` or Jinja/Helm filters.
        let forbidden: Set<Character> = ["(", ")", "{", "}", "[", "]", "\"", "'", ";", "|", "=", ","]
        if label.contains(where: { forbidden.contains($0) }) { return false }
        if label.contains("."), !label.contains(" ") { return false }
        return label.contains(where: { $0.isLetter || $0.isNumber })
    }
}
