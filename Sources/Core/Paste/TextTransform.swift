// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// A text transformation applied to a clipboard item's content at paste time.
/// Each case maps 1-to-1 to an option in the "Paste as…" context-menu submenu.
public enum TextTransform: String, CaseIterable, Sendable {
    case stripFormatting = "Plain Text"
    case cleanAIFormatting = "Clean AI Formatting"
    case uppercase = "UPPERCASE"
    case lowercase
    case titleCase = "Title Case"
    case sentenceCase = "Sentence Case"
    case trimWhitespace = "Trim Whitespace"
    case unwrapLines = "Unwrap Lines"
    case fixBrokenLines = "Fix Broken Lines"
    case removeDuplicateLines = "Remove Duplicate Lines"
    case sortLinesAZ = "Sort Lines A→Z"
    case sortLinesZA = "Sort Lines Z→A"
    case reverseLines = "Reverse Lines"
    /// Offered only when the clip is a JSON document that is not yet indented, or comma or tab separated rows (ADR
    /// 0009).
    case json = "JSON"
    case jsonMinify = "JSON Minify"
    case stripHTML = "Strip HTML Tags"
    case base64Encode = "Base64 Encode"
    case base64Decode = "Base64 Decode"
    case urlEncode = "URL Encode"
    case urlDecode = "URL Decode"
    case htmlEncode = "HTML Encode"
    case htmlDecode = "HTML Decode"
    case jsonEscape = "JSON Escape"
    case jsonUnescape = "JSON Unescape"
    case backslashEscape = "Backslash Escape"
    case backslashUnescape = "Backslash Unescape"
    case unicodeEscape = "Unicode Escape"
    case unicodeUnescape = "Unicode Unescape"
    case regexEscape = "Regex Escape"
    case shellQuote = "Shell Quote"
    case removeTrackingParams = "Remove Tracking Parameters"
    case slugCase = "Slug-Case"
    case camelCase
    case pascalCase = "PascalCase"
    case sha256Hash = "SHA-256 Hash"
    case md5Hash = "MD5 Hash"
    /// URL-specific: formats as a Markdown inline link `[url](url)`.
    case urlMarkdownLink = "Markdown Link"
    /// Code-specific: wraps the snippet in a triple-backtick fence.
    case markdownCodeBlock = "Markdown Code Block"
    /// Offered only when the clip kept HTML or RTF with structure. The conversion needs the stored formatting, so
    /// `StructuredPaste` makes it; `apply` has only the plain text, which is already as plain as it gets.
    case markdown = "Markdown"
    /// Offered only when the clip is a shell command with leading prompts (`$ `, `% `, `❯ `) or `\` line continuations.
    case cleanedCommand = "Clean Command"

    /// True for contextual transforms decided on demand by `StructuredPaste` rather than always offered.
    public var isStructuredOnly: Bool {
        self == .json || self == .markdown || self == .cleanedCommand
    }

    /// The always-offered entries of Paste As and Copy As for a kind of clip. Contextual transforms (JSON, Markdown,
    /// Clean Command) depend on what the clip holds and come from `StructuredPaste`.
    public static func available(for type: ClipboardType) -> [TextTransform] {
        let general = allCases.filter { ![.urlMarkdownLink, .markdownCodeBlock].contains($0) && !$0.isStructuredOnly }
        switch type {
        case .url:
            return [.urlMarkdownLink, .removeTrackingParams, .urlEncode, .urlDecode, .stripFormatting, .trimWhitespace]
        case .code:
            return [.markdownCodeBlock] + general.filter { $0 != .fixBrokenLines }
        case .color:
            return []
        case .text:
            return general
        default:
            return []
        }
    }

    public enum Group: Hashable, CaseIterable, Sendable {
        case plainText, caseAndNaming, lines, encoding, escaping, hashing

        public var isSubmenu: Bool {
            switch self {
            case .plainText, .caseAndNaming: false
            case .lines, .encoding, .escaping, .hashing: true
            }
        }

        public var title: String {
            switch self {
            case .plainText: String(localized: "Plain")
            case .caseAndNaming: String(localized: "Case")
            case .lines: String(localized: "Lines")
            case .encoding: String(localized: "Encode and Convert")
            case .escaping: String(localized: "Escape and Unescape")
            case .hashing: String(localized: "Hash")
            }
        }
    }

    public var group: Group {
        switch self {
        case .stripFormatting, .cleanAIFormatting, .markdownCodeBlock, .urlMarkdownLink, .cleanedCommand:
            .plainText
        case .uppercase, .lowercase, .titleCase, .sentenceCase, .slugCase, .camelCase, .pascalCase:
            .caseAndNaming
        case .trimWhitespace, .unwrapLines, .fixBrokenLines, .removeDuplicateLines, .sortLinesAZ, .sortLinesZA,
             .reverseLines:
            .lines
        case .json, .jsonMinify, .stripHTML, .base64Encode, .base64Decode, .urlEncode, .urlDecode,
             .htmlEncode, .htmlDecode, .removeTrackingParams, .markdown:
            .encoding
        case .jsonEscape, .jsonUnescape, .backslashEscape, .backslashUnescape, .unicodeEscape, .unicodeUnescape,
             .regexEscape, .shellQuote:
            .escaping
        case .sha256Hash, .md5Hash:
            .hashing
        }
    }

    public static func grouped(_ transforms: [TextTransform]) -> [(group: Group, transforms: [TextTransform])] {
        Group.allCases.compactMap { group in
            let members = transforms.filter { $0.group == group }
            return members.isEmpty ? nil : (group, members)
        }
    }

    public var symbolName: String {
        switch self {
        case .stripFormatting: "textformat.alt"
        case .cleanAIFormatting: "sparkles"
        case .uppercase: "textformat.size.larger"
        case .lowercase: "textformat.size.smaller"
        case .titleCase: "textformat"
        case .sentenceCase: "textformat.abc"
        case .trimWhitespace: "text.badge.minus"
        case .unwrapLines: "arrow.left.and.right"
        case .fixBrokenLines: "text.justify.left"
        case .removeDuplicateLines: "line.3.horizontal.decrease"
        case .sortLinesAZ: "arrow.up.doc"
        case .sortLinesZA: "arrow.down.doc"
        case .reverseLines: "arrow.up.arrow.down"
        case .json: "curlybraces"
        case .jsonMinify: "curlybraces.square"
        case .stripHTML: "chevron.left.forwardslash.chevron.right"
        case .base64Encode: "lock.doc"
        case .base64Decode: "lock.open"
        case .urlEncode: "link"
        case .urlDecode: "link.badge.plus"
        case .htmlEncode, .htmlDecode: "chevron.left.forwardslash.chevron.right"
        case .jsonEscape, .jsonUnescape, .backslashEscape, .backslashUnescape: "textformat.abc.dottedunderline"
        case .unicodeEscape, .unicodeUnescape: "character"
        case .regexEscape: "asterisk"
        case .shellQuote: "terminal"
        case .removeTrackingParams: "line.diagonal.arrow"
        case .slugCase: "minus"
        case .camelCase: "character.cursor.ibeam"
        case .pascalCase: "textformat.abc.dottedunderline"
        case .sha256Hash: "checkmark.shield"
        case .md5Hash: "number.square"
        case .urlMarkdownLink: "link.badge.plus"
        case .markdownCodeBlock: "chevron.left.forwardslash.chevron.right"
        case .markdown: "doc.richtext"
        case .cleanedCommand: "terminal"
        }
    }

    public func apply(to text: String) -> String {
        switch self {
        case .stripFormatting, .uppercase, .lowercase, .titleCase, .sentenceCase,
             .trimWhitespace, .unwrapLines, .removeDuplicateLines,
             .sortLinesAZ, .sortLinesZA, .reverseLines:
            applyCaseOrLine(to: text)
        case .json, .jsonMinify, .stripHTML,
             .base64Encode, .base64Decode, .urlEncode, .urlDecode, .removeTrackingParams:
            applyEncodeOrFormat(to: text)
        case .htmlEncode, .htmlDecode, .jsonEscape, .jsonUnescape, .backslashEscape, .backslashUnescape,
             .unicodeEscape, .unicodeUnescape, .regexEscape, .shellQuote:
            applyEscaping(to: text)
        case .slugCase, .camelCase, .pascalCase:
            applyWordCase(to: text)
        case .sha256Hash, .md5Hash:
            applyHash(to: text)
        case .cleanAIFormatting:
            AIFormattingCleaner.cleaned(text)
        case .fixBrokenLines:
            BrokenLineRepair.repaired(text)
        case .urlMarkdownLink:
            "[\(text)](\(text))"
        case .markdownCodeBlock:
            "```\n\(text)\n```"
        case .markdown:
            text
        case .cleanedCommand:
            ShellCommandCleaner.cleaned(text) ?? text
        }
    }

    /// Variant that injects the detected language into a markdown code fence.
    public func apply(to text: String, language: String?) -> String {
        guard self == .markdownCodeBlock, let lang = language, !lang.isEmpty else {
            return apply(to: text)
        }
        return "```\(lang)\n\(text)\n```"
    }

    private func applyCaseOrLine(to text: String) -> String {
        switch self {
        case .stripFormatting: return text
        case .uppercase: return text.uppercased()
        case .lowercase: return text.lowercased()
        case .titleCase: return text.titleCased()
        case .sentenceCase: return text.sentenceCased()
        case .trimWhitespace: return text.trimmingCharacters(in: .whitespacesAndNewlines)
        case .unwrapLines:
            return text.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        case .removeDuplicateLines:
            var seen = Set<String>()
            return text.components(separatedBy: "\n")
                .filter { seen.insert($0).inserted }
                .joined(separator: "\n")
        case .sortLinesAZ:
            return text.components(separatedBy: "\n").sorted().joined(separator: "\n")
        case .sortLinesZA:
            return text.components(separatedBy: "\n").sorted().reversed().joined(separator: "\n")
        case .reverseLines:
            return text.components(separatedBy: "\n").reversed().joined(separator: "\n")
        default: return text
        }
    }

    private func applyEncodeOrFormat(to text: String) -> String {
        switch self {
        case .json: return JSONDocument.formatted(text) ?? text
        case .jsonMinify:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let (obj, _) = JSONDepthGuard.parseLenientJSON(trimmed, maxBytes: JSONDocument.maxInputBytes),
                  let minified = try? JSONSerialization.data(
                      withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes]
                  ),
                  let result = String(data: minified, encoding: .utf8) else { return text }
            return result
        case .stripHTML: return text.strippingHTMLTags()
        case .base64Encode: return Data(text.utf8).base64EncodedString()
        case .base64Decode:
            guard let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
                  let decoded = String(data: data, encoding: .utf8) else { return text }
            return decoded
        case .urlEncode: return text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
        case .urlDecode: return text.removingPercentEncoding ?? text
        case .removeTrackingParams: return TrackingParameters.removed(from: text)
        default: return text
        }
    }

    private func applyEscaping(to text: String) -> String {
        switch self {
        case .htmlEncode: TextEscaping.htmlEncode(text)
        case .htmlDecode: TextEscaping.htmlDecode(text)
        case .jsonEscape: TextEscaping.jsonEscape(text)
        case .jsonUnescape: TextEscaping.jsonUnescape(text) ?? text
        case .backslashEscape: TextEscaping.backslashEscape(text)
        case .backslashUnescape: TextEscaping.backslashUnescape(text) ?? text
        case .unicodeEscape: TextEscaping.unicodeEscape(text)
        case .unicodeUnescape: TextEscaping.unicodeUnescape(text) ?? text
        case .regexEscape: TextEscaping.regexEscape(text)
        case .shellQuote: TextEscaping.shellQuote(text)
        default: text
        }
    }

    private func applyWordCase(to text: String) -> String {
        switch self {
        case .slugCase: text.toSlugCase()
        case .camelCase: text.toCamelCase()
        case .pascalCase: text.toPascalCase()
        default: text
        }
    }

    private func applyHash(to text: String) -> String {
        let data = Data(text.utf8)
        switch self {
        case .sha256Hash:
            return data.sha256Hex
        case .md5Hash:
            return Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
        default: return text
        }
    }
}

private extension String {
    func titleCased() -> String {
        components(separatedBy: .whitespaces)
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    func sentenceCased() -> String {
        guard let first else { return self }
        return first.uppercased() + lowercased().dropFirst()
    }

    func strippingHTMLTags() -> String {
        var result = self
        while let open = result.range(of: "<"),
              let close = result.range(of: ">", range: open.upperBound..<result.endIndex)
        {
            result.removeSubrange(open.lowerBound..<close.upperBound)
        }
        result = result
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
        return result
    }

    func toSlugCase() -> String {
        lowercased()
            .components(separatedBy: .alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
    }

    func toCamelCase() -> String {
        let words = wordsSplit()
        guard let first = words.first else { return self }
        return first.lowercased() + words.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
            .joined()
    }

    func toPascalCase() -> String {
        wordsSplit()
            .map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
            .joined()
    }

    func wordsSplit() -> [String] {
        components(separatedBy: .alphanumerics.inverted).filter { !$0.isEmpty }
    }
}
