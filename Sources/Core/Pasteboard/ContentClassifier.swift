// SPDX-License-Identifier: MIT
import Foundation

/// Refines a string payload into a finer-grained `ClipboardType`. Runs after
/// `PasteboardTypeDetector` so we already know it's text. Detects hex colors, URLs, and code.
public enum ContentClassifier {
    public struct Result: Sendable, Equatable {
        public let type: ClipboardType
        public let detectedLanguage: String?
        public let extractedURL: URL?

        public init(type: ClipboardType, detectedLanguage: String? = nil, extractedURL: URL? = nil) {
            self.type = type
            self.detectedLanguage = detectedLanguage
            self.extractedURL = extractedURL
        }
    }

    /// Matches all common CSS color formats:
    /// - `#RGB` / `#RRGGBB` / `#RRGGBBAA` (hash required for 3-char shorthand)
    /// - `RRGGBB` / `RRGGBBAA` (hash optional for 6/8-char forms, but a run of digits alone is a number)
    /// The functional forms (`rgb()`, `rgba()`, `hsl()`, `hsla()`) are read by `ColorLiteralParser.isFunctionalColor`.
    private static let colorPatternRegex = try? NSRegularExpression(
        pattern: #"^(#(?:[0-9A-Fa-f]{3,4}|[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})|[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?)$"#,
        options: [.caseInsensitive]
    )

    /// Standalone URL — leading/trailing whitespace tolerated.
    private static let urlRegex = try? NSRegularExpression(
        pattern: #"^\s*(https?|file)://\S+\s*$"#,
        options: [.caseInsensitive]
    )

    /// Strong code anchors — one match alone classifies the text as code, and the
    /// associated language is returned without further keyword counting. These
    /// patterns are deliberately conservative so prose like "let's also fix bugs"
    /// or "function as a noun" never trips them.
    private static let strongAnchorPatterns: [(String, String)] = [
        // Order matters — more specific anchors first so `func main()` after
        // `package main` is correctly attributed to Go, not Swift.
        ("shell", #"^#!\s*/"#), // shebang
        ("go", #"^package\s+\w+\s*$"#), // Go package decl
        ("go", #"\bfunc\s+\(\w+\s+\*?\w+\)\s+\w+\("#), // receiver func
        ("html", #"<!DOCTYPE\s+html"#),
        ("html", #"<(html|body|head|script|style)\b[^>]{0,200}>"#),
        ("xml", #"^\s*<\?xml\b"#),
        ("xml", #"<!DOCTYPE\s+plist\b"#),
        (
            "graphql",
            #"^\s*(?:query|mutation|subscription|fragment)\s+[A-Za-z_]\w*"#
                + #"(?:\s*\([^)]{0,200}\))?(?:\s+on\s+[A-Za-z_]\w*)?\s*\{"#
        ),
        (
            "css",
            #"^\s*(?:@media\s*\(|@keyframes\s+[A-Za-z_-]|"#
                + #"(?::root|[.#]?[A-Za-z][A-Za-z0-9_-]*(?:\s*,\s*[.#]?[A-Za-z][A-Za-z0-9_-]*)*)\s*\{"#
                + #"[^\}]{1,400}[a-z-]+\s*:\s*[^;\{\}]+;[^\}]{0,400}[a-z-]+\s*:\s*[^;\{\}]+;)"#
        ),
        ("python", #"\bdef\s+\w+\s*\("#), // def foo(
        ("python", #"\bif\s+__name__\s*==\s*['\"]__main__"#),
        ("rust", #"\bpub\s+(fn|struct|enum)\b"#),
        ("rust", #"\bfn\s+\w+\s*(<[^>]{1,200}>)?\s*\("#), // fn foo(
        ("javascript", #"\bfunction\s+\w+\s*\("#), // function foo(
        ("javascript", #"\bconst\s+\w+\s*=\s*(\([^)]{0,200}\)\s*=>|async\s)"#),
        ("javascript", #"\b(require|module\.exports)\s*\("#),
        ("swift", #"\b@MainActor\b"#), // attribute
        ("swift", #"\bimport\s+(Foundation|SwiftUI|UIKit|AppKit|Combine|SwiftData)\b"#),
        ("swift", #"\bfunc\s+\w+\s*(<[^>]{1,200}>)?\s*\("#), // func foo(
        ("ruby", #"\bclass\s+[A-Z]\w*(\s*<\s*[A-Z]\w*)?\s*$"#),
        ("sql", #"\b(SELECT\s+[\w*,\s]{1,200}?\s+FROM|INSERT\s+INTO\s+\w+|CREATE\s+TABLE)\b"#),
        (
            "sql",
            #"^\s*(?:BEGIN(?:\s+(?:TRANSACTION|WORK|ISOLATION\s+LEVEL\s+\w+(?:\s+\w+)?|"#
                + #"READ\s+(?:ONLY|WRITE)|DEFERRED|IMMEDIATE|EXCLUSIVE))?|"#
                + #"COMMIT(?:\s+(?:TRANSACTION|WORK))?|"#
                + #"ROLLBACK(?:\s+(?:TRANSACTION|WORK|TO\s+(?:SAVEPOINT\s+)?\w+))?|"#
                + #"START\s+TRANSACTION)\s*;\s*$"#
        ),
        (
            "sql",
            #"\b(?:UPDATE\s+[A-Za-z_]\w*\s+SET\s+[A-Za-z_]\w*\s*=|"#
                + #"DELETE\s+FROM\s+[A-Za-z_]\w*|"#
                + #"(?:ALTER|DROP)\s+(?:TABLE|INDEX|VIEW|DATABASE)\s+(?:IF\s+EXISTS\s+)?[A-Za-z_]\w*|"#
                + #"WITH\s+[A-Za-z_]\w*\s+AS\s*\()"#
        ),
        ("markdown-fence", "```[a-zA-Z0-9_+-]*\\n") // ```lang\n
    ]

    private static let compiledStrongAnchors: [(String, NSRegularExpression)] = strongAnchorPatterns
        .compactMap { language, pattern in
            regex(pattern).map { (language, $0) }
        }

    /// Weak language keywords — need multiple distinct hits plus structural
    /// punctuation to classify as code. Tuned to avoid prose false positives.
    private static let weakKeywordPatterns: [(String, String)] = [
        ("swift", #"\b(guard|struct|protocol|extension)\b"#),
        ("python", #"\b(lambda|elif|yield|raise)\b"#),
        ("javascript", #"\b(=>|await|async\s+function|export\s+(default|const|function))"#),
        ("rust", #"\b(impl\s+\w|trait\s+\w|match\s+\w+\s*\{|Result<)"#),
        ("go", #"\b(interface\s*\{|chan\s+\w|defer\s+\w)\b"#),
        ("ruby", #"\b(attr_accessor|attr_reader|puts\s+["'])"#),
        ("shell", #"^\s*\$\s+\w"#),
        ("html", #"<\/[a-z]+>"#),
        ("sql", #"\b(WHERE\s+\w+\s*=|GROUP\s+BY|ORDER\s+BY)\b"#)
    ]

    private static let compiledWeakKeywords: [(String, NSRegularExpression)] = weakKeywordPatterns
        .compactMap { language, pattern in
            regex(pattern).map { (language, $0) }
        }

    private static func regex(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])
    }

    /// The code heuristics read this much of a copy: the first 50,000 characters say what kind of text it is, and the
    /// patterns are run over it several times each, so a 10 MB copy must not cost 10 MB of regex work.
    static let maxAnalysedCharacters = 50_000

    /// Structural evidence — paired with weak keywords to confirm "this is code,
    /// not prose that happens to use a programming word."
    private static let structuralCharRegex = try? NSRegularExpression(
        pattern: #"(?:\{[\s\S]{0,4000}?\}|;\s*$|=>|::|\)\s*\{)"#,
        options: [.anchorsMatchLines]
    )

    private static func isBareNumber(_ text: String) -> Bool {
        text.allSatisfy(\.isASCII) && text.allSatisfy(\.isNumber)
    }

    /// `#178`, `#404` or `#1234`: differing digits after a hash are an issue number or a status code far more often
    /// than
    /// a colour, and `#cafe` is a hashtag (`HexColorParser.isAmbiguousShorthand`). `#000`, `#999`, `#ffff`, `#f008` and
    /// three characters with a letter stay colours.
    private static func isReferenceNumber(_ text: String) -> Bool {
        text.hasPrefix("#") && HexColorParser.isAmbiguousShorthand(text.dropFirst())
    }

    /// `decade`, `facade`, `deadbeef`: six or eight letters that all happen to be hex digits are a word. A colour's
    /// preview is the one preview stored unencrypted (ADR 0002), so a word must not be taken for one.
    private static func isBareLettersWord(_ text: String) -> Bool {
        !text.hasPrefix("#") && text.allSatisfy(\.isLetter)
    }

    /// Classify a plain-text payload. Returns the best refinement, defaulting to `.text`.
    public static func classify(text: String) -> Result {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return Result(type: .text) }

        let range = NSRange(trimmed.startIndex..., in: trimmed)

        // Color literals: hex, rgb(), rgba(), hsl(), hsla()
        if let regex = colorPatternRegex,
           regex.numberOfMatches(in: trimmed, range: range) > 0,
           !isBareNumber(trimmed), !isReferenceNumber(trimmed), !isBareLettersWord(trimmed)
        {
            return Result(type: .color)
        }
        if ColorLiteralParser.isFunctionalColor(trimmed) { return Result(type: .color) }

        // URL
        if let regex = urlRegex,
           regex.numberOfMatches(in: trimmed, range: range) > 0,
           let url = URL(string: trimmed)
        {
            return Result(type: .url, extractedURL: url)
        }

        if SVGThumbnail.isSVGDocument(trimmed) {
            return Result(type: .code, detectedLanguage: ClipboardType.svgLanguage)
        }

        if JSONText.isJSONDocument(trimmed) {
            return Result(type: .code, detectedLanguage: JSONText.language)
        }

        let trimmedSample = String(trimmed.prefix(maxAnalysedCharacters))
        if isDockerfileDocument(trimmedSample) {
            return Result(type: .code, detectedLanguage: "dockerfile")
        }

        // Code (heuristic): at least two distinct language groups OR an unambiguous shebang.
        let rawSample = String(text.prefix(maxAnalysedCharacters))
        if let language = detectCodeLanguage(in: rawSample) {
            return Result(type: .code, detectedLanguage: language)
        }

        if ShellCommandClassifier.isShellCommand(trimmedSample) {
            return Result(type: .code, detectedLanguage: "shell")
        }

        if isTOMLDocument(trimmed) {
            return Result(type: .code, detectedLanguage: "toml")
        }

        if isYAMLDocument(trimmed) {
            return Result(type: .code, detectedLanguage: "yaml")
        }

        if MarkdownDetector.isMarkdown(rawSample) {
            return Result(type: .text, detectedLanguage: MarkdownDetector.language)
        }

        return Result(type: .text)
    }

    private static func detectCodeLanguage(in text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)

        // Tier 1: a single strong anchor is enough. Markdown fences declare their
        // own language; fall through to weak-keyword matching to pick a label.
        for (language, regex) in compiledStrongAnchors where regex.firstMatch(in: text, range: range) != nil {
            if language == "markdown-fence" {
                // Fence opens; pick the dominant weak language inside or default to "text".
                return dominantWeakLanguage(in: text, range: range) ?? "text"
            }
            return language
        }

        // Tier 2: ≥3 distinct weak languages AND structural punctuation. Prevents
        // prose like "let's also fix bugs and functions" from triggering code.
        let hits = weakLanguageHits(in: text, range: range)
        guard hits.count >= 3 else { return nil }
        guard let regex = structuralCharRegex,
              regex.numberOfMatches(in: text, range: range) > 0 else { return nil }
        return hits.max { $0.value < $1.value }?.key
    }

    /// Linear-time Dockerfile check (first 64 lines): requires a `FROM <image>` directive before or after
    /// optional `ARG` / `#` comment lines, plus at least one concrete build instruction (`RUN`, `CMD`, `COPY`, etc.).
    private static func isDockerfileDocument(_ text: String) -> Bool {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).prefix(64)
        var sawFrom = false
        var sawInstruction = false
        let instructions: Set = [
            "RUN", "CMD", "ENTRYPOINT", "COPY", "ADD", "WORKDIR",
            "ENV", "EXPOSE", "LABEL", "USER", "VOLUME", "HEALTHCHECK", "SHELL", "STOPSIGNAL"
        ]
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(maxSplits: 2, omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
            guard parts.count >= 2 else { continue }
            let keyword = parts[0].uppercased()
            if !sawFrom {
                if keyword == "ARG" { continue }
                if keyword == "FROM" {
                    sawFrom = true
                    continue
                }
                return false
            }
            if instructions.contains(keyword) {
                sawInstruction = true
                break
            }
        }
        return sawFrom && sawInstruction
    }

    private static func weakLanguageHits(in text: String, range: NSRange) -> [String: Int] {
        var matches: [String: Int] = [:]
        for (language, regex) in compiledWeakKeywords {
            let count = regex.numberOfMatches(in: text, range: range)
            if count > 0 {
                matches[language, default: 0] += count
            }
        }
        return matches
    }

    private static func dominantWeakLanguage(in text: String, range: NSRange) -> String? {
        weakLanguageHits(in: text, range: range).max { $0.value < $1.value }?.key
    }

    private static let tomlTableHeaderRegex = try? NSRegularExpression(
        pattern: #"^\s*\[\[?[A-Za-z_][A-Za-z0-9_-]*(?:\.[A-Za-z0-9_-]+)*\]\]?\s*$"#
    )
    private static let tomlKeyValueRegex = try? NSRegularExpression(
        pattern: #"^\s*[A-Za-z_][A-Za-z0-9_.-]{0,40}\s*=\s*"#
            + #"(?:"[^"\n]*"|'[^'\n]*'|true|false|-?\d[\d._]*|\[[^\n]*\])\s*(?:#.*)?$"#
    )

    /// Strict TOML detector: requires at least one `[table]` / `[[array]]` header AND ≥2 typed `key = value` lines,
    /// avoiding bare `key = value` `.env` files that belong to `SecretDetector`.
    private static func isTOMLDocument(_ trimmed: String) -> Bool {
        guard trimmed.utf8.count <= JSONText.maxCharacters * 4,
              trimmed.count <= JSONText.maxCharacters, trimmed.contains("\n"),
              let headerRegex = tomlTableHeaderRegex, let kvRegex = tomlKeyValueRegex else { return false }
        var hasHeader = false
        var kvLines = 0
        for rawLine in trimmed.components(separatedBy: "\n").prefix(64) {
            let t = rawLine.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("#") { continue }
            let range = NSRange(rawLine.startIndex..., in: rawLine)
            if headerRegex.firstMatch(in: rawLine, range: range) != nil {
                hasHeader = true
            } else if kvRegex.firstMatch(in: rawLine, range: range) != nil {
                kvLines += 1
            } else {
                return false
            }
        }
        return hasHeader && kvLines >= 2
    }

    private static let yamlKeyLineRegex = try? NSRegularExpression(
        pattern: #"^\s*[A-Za-z_][A-Za-z0-9_.-]{0,31}:(?:\s+\S.*|\s*)$"#
    )
    private static let yamlListLineRegex = try? NSRegularExpression(
        pattern: #"^\s+-\s+\S.*$"#
    )

    /// Conservative YAML detector: requires `^---` + ≥2 clean `key: value` lines, or ≥3 clean `key: value` lines
    /// with at least one nested/scalar config entry and no prose/URL-scheme false positives.
    private static func isYAMLDocument(_ trimmed: String) -> Bool {
        guard trimmed.utf8.count <= JSONText.maxCharacters * 4,
              trimmed.count <= JSONText.maxCharacters, trimmed.contains("\n"),
              let keyRegex = yamlKeyLineRegex, let listRegex = yamlListLineRegex else { return false }
        var hasDocumentMarker = false
        var keyLines = 0
        var hasNonEmptyValue = false
        var hasIndentation = false
        var contentLines = 0
        for rawLine in trimmed.components(separatedBy: "\n").prefix(64) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line == "..." { continue }
            if contentLines == 0, line == "---" {
                hasDocumentMarker = true
                continue
            }
            contentLines += 1
            let nsRange = NSRange(rawLine.startIndex..., in: rawLine)
            if keyRegex.firstMatch(in: rawLine, range: nsRange) != nil {
                guard !isURLSchemeLine(line) else { return false }
                keyLines += 1
                hasIndentation = hasIndentation || rawLine.first == " "
                hasNonEmptyValue = hasNonEmptyValue || yamlLineHasValue(line)
            } else if listRegex.firstMatch(in: rawLine, range: nsRange) != nil {
                hasIndentation = true
            } else {
                return false
            }
        }
        guard hasNonEmptyValue else { return false }
        return hasDocumentMarker ? keyLines >= 2 : (keyLines >= 3 && (hasIndentation || keyLines >= 4))
    }

    private static func isURLSchemeLine(_ line: String) -> Bool {
        line.hasPrefix("http:") || line.hasPrefix("https:") || line.hasPrefix("mailto:")
    }

    private static func yamlLineHasValue(_ line: String) -> Bool {
        guard let colon = line.firstIndex(of: ":") else { return false }
        return !line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces).isEmpty
    }
}
