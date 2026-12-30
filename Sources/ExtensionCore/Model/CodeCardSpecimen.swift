// SPDX-License-Identifier: MIT
import Foundation

/// Semantic lenses and calm 3-tone syntax tokenization for code & structured data cards (C4):
/// JSON Key-Value Table (minified & pretty), `❯` CLI / Terminal, Unified Diff, Error / Stack Trace,
/// and dedented 3-tone syntax highlighting (keyword / string / comment). Strictly O(n) on `≤ 500` char previews.
public enum CodeCardSpecimen: Equatable, Sendable {
    public struct JSONPair: Equatable, Sendable {
        public let key: String
        public let value: String

        public init(key: String, value: String) {
            self.key = key
            self.value = value
        }
    }

    public struct CLICommand: Equatable, Sendable {
        public let binary: String
        public let arguments: String

        public init(binary: String, arguments: String) {
            self.binary = binary
            self.arguments = arguments
        }
    }

    public enum DiffKind: Equatable, Sendable {
        case added, removed, hunk, context
    }

    public struct DiffLine: Equatable, Sendable {
        public let kind: DiffKind
        public let text: String

        public init(kind: DiffKind, text: String) {
            self.kind = kind
            self.text = text
        }
    }

    public enum SyntaxTone: Equatable, Sendable {
        case plain, keyword, string, comment
    }

    public struct SyntaxSpan: Equatable, Sendable {
        public let tone: SyntaxTone
        public let text: String

        public init(tone: SyntaxTone, text: String) {
            self.tone = tone
            self.text = text
        }
    }

    case jsonObject(pairs: [JSONPair], totalKeys: Int)
    case jsonArray(items: [String], totalCount: Int)
    case httpRequest(method: String, host: String, path: String?, metaSummary: String?)
    case cli(commands: [CLICommand])
    case diff(lines: [DiffLine])
    case errorTrace(headline: String, frames: [String])
    case highlighted(lines: [[SyntaxSpan]])

    /// Compact type badge shown on structured JSON key-value/array lenses (`"{}"` / `"[]"`).
    public var formatBadge: String? {
        switch self {
        case .jsonObject: "{}"
        case .jsonArray: "[]"
        default: nil
        }
    }

    public static let maxLines = 10

    public static func parse(_ raw: String, language: String? = nil) -> CodeCardSpecimen {
        let cleaned = DisplayTextSanitizer.stripBidiOverrides(raw)
        let bounded = cleaned.count > CardPreviewText.previewLength
            ? String(cleaned.prefix(CardPreviewText.previewLength)) : cleaned
        let trimmed = bounded.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .highlighted(lines: []) }

        if let json = parseJSON(trimmed) { return json }
        if let diff = parseDiff(trimmed) { return diff }
        if let trace = parseErrorTrace(trimmed) { return trace }
        if let http = parseHTTPRequest(trimmed) { return http }
        if let cli = parseCLI(trimmed, language: language) { return cli }

        let dedented = dedent(trimmed)
        let lines = dedented.components(separatedBy: "\n").prefix(maxLines)
        return .highlighted(lines: lines.map { tokenizeLine($0) })
    }

    /// Strips the common leading whitespace indentation shared by all non-empty lines so deeply indented snippets
    /// don't hug the right edge of narrow cards.
    public static func dedent(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        let nonEmpty = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !nonEmpty.isEmpty else { return text }
        let minIndent = nonEmpty.map { line -> Int in
            var spaces = 0
            for ch in line {
                if ch == " " { spaces += 1 } else if ch == "\t" { spaces += 2 } else { break }
            }
            return spaces
        }.min() ?? 0
        guard minIndent > 0 else { return text }
        return lines.map { line in
            var remaining = minIndent
            var idx = line.startIndex
            while idx < line.endIndex, remaining > 0 {
                if line[idx] == " " { remaining -= 1 } else if line[idx] == "\t" { remaining -= 2 } else { break }
                idx = line.index(after: idx)
            }
            return String(line[idx...])
        }.joined(separator: "\n")
    }

    // MARK: - JSON Key-Value Table (minified & pretty)

    private static func parseJSON(_ trimmed: String) -> CodeCardSpecimen? {
        guard let (obj, _) = JSONDepthGuard.parseLenientJSON(trimmed) else {
            return nil
        }
        if let dict = obj as? [String: Any], !dict.isEmpty {
            let keys = dict.keys.sorted()
            let pairs = keys.prefix(6).map { key in
                JSONPair(key: key, value: summarizeJSONValue(dict[key]))
            }
            return .jsonObject(pairs: pairs, totalKeys: keys.count)
        }
        if let array = obj as? [Any], !array.isEmpty {
            let items = array.prefix(6).map { summarizeJSONValue($0) }
            return .jsonArray(items: items, totalCount: array.count)
        }
        return nil
    }

    private static func summarizeJSONValue(_ value: Any?) -> String {
        switch value {
        case let str as String:
            return str.count > 36 ? String(str.prefix(35)) + "\u{2026}" : str
        case let num as NSNumber:
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return num.boolValue ? "true" : "false"
            }
            return num.stringValue
        case let dict as [String: Any]:
            return "{ \(dict.count) \(dict.count == 1 ? "key" : "keys") }"
        case let arr as [Any]:
            return "[ \(arr.count) ]"
        case is NSNull, nil:
            return "null"
        default:
            return String(describing: value ?? "null")
        }
    }

    // MARK: - Unified Diff

    private static func parseDiff(_ trimmed: String) -> CodeCardSpecimen? {
        let rawLines = trimmed.components(separatedBy: "\n")
        var hasHeader = false
        var addedOrRemoved = 0
        var out: [DiffLine] = []

        for line in rawLines {
            if line.hasPrefix("diff --git ") || line.hasPrefix("index ") || line.hasPrefix("--- ")
                || line.hasPrefix("+++ ")
            {
                hasHeader = true
                continue
            }
            if line.hasPrefix("@@") {
                hasHeader = true
                if out.count < maxLines { out.append(DiffLine(kind: .hunk, text: line)) }
            } else if line.hasPrefix("+"), !line.hasPrefix("+++") {
                addedOrRemoved += 1
                if out.count < maxLines { out.append(DiffLine(kind: .added, text: String(line.dropFirst()))) }
            } else if line.hasPrefix("-"), !line.hasPrefix("---") {
                addedOrRemoved += 1
                if out.count < maxLines { out.append(DiffLine(kind: .removed, text: String(line.dropFirst()))) }
            } else if out.count < maxLines, !line.isEmpty {
                out.append(DiffLine(kind: .context, text: line.hasPrefix(" ") ? String(line.dropFirst()) : line))
            }
        }
        guard (hasHeader && addedOrRemoved >= 1) || addedOrRemoved >= 2 else { return nil }
        return .diff(lines: out)
    }

    // MARK: - Error / Stack Trace

    private static let errorPrefixes = [
        "Error:", "Fatal error:", "FATAL:", "panic:", "TypeError:", "ReferenceError:", "SyntaxError:",
        "ValueError:", "KeyError:", "RuntimeError:", "AssertionError:", "Thread ", "Unhandled ",
        "Traceback (most recent call last):"
    ]

    private static func parseErrorTrace(_ trimmed: String) -> CodeCardSpecimen? {
        let lines = trimmed.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.count >= 2 else { return nil }

        let headlineIndex = lines.firstIndex { line in
            errorPrefixes.contains(where: { line.hasPrefix($0) })
                || line.contains("Exception:") || line.contains("Error:")
        }
        guard let headlineIndex else { return nil }
        let frameLines = lines.enumerated().compactMap { idx, line -> String? in
            guard idx != headlineIndex else { return nil }
            if line.hasPrefix("at ") || line.hasPrefix("File \"") || line.contains(".swift:")
                || line.contains(".ts:") || line.contains(".js:") || line.contains(".py:")
                || line.contains(".go:") || line.contains(".rs:")
            {
                return line
            }
            return nil
        }
        guard !frameLines.isEmpty else { return nil }
        return .errorTrace(headline: lines[headlineIndex], frames: Array(frameLines.prefix(4)))
    }

    // MARK: - CLI / Terminal

    private static let knownShellBinaries: Set<String> = [
        "git", "brew", "npm", "npx", "pnpm", "yarn", "swift", "xcodebuild", "xcrun", "docker", "kubectl", "helm",
        "terraform", "curl", "wget", "ssh", "scp", "rsync", "gh", "cargo", "python", "python3", "pip", "pip3",
        "pytest", "uv", "make", "cd", "ls", "rg", "grep", "find", "sed", "awk", "jq", "tar", "chmod", "chown",
        "mkdir", "rm", "cp", "mv", "cat", "lsof", "pbcopy", "pbpaste", "psql", "sqlite3", "redis-cli", "ffmpeg",
        "sudo", "tart", "wrangler", "cf", "go", "node", "bun", "deno", "ollama", "launchctl", "defaults",
        "codesign", "openssl"
    ]

    private static func unwrapOuterBackticks(_ trimmed: String) -> String {
        guard trimmed.count >= 4,
              !trimmed.contains(where: \.isNewline),
              trimmed.hasPrefix("`"), trimmed.hasSuffix("`"),
              !trimmed.hasPrefix("```") else { return trimmed }
        let inner = String(trimmed.dropFirst().dropLast())
        guard !inner.contains("`") else { return trimmed }
        return inner.trimmingCharacters(in: .whitespaces)
    }

    private static func parseCLI(_ trimmed: String, language: String?) -> CodeCardSpecimen? {
        let unwrapped = unwrapOuterBackticks(trimmed)
        let rawLines = joinContinuations(unwrapped)
        guard !rawLines.isEmpty, rawLines.count <= 4 else { return nil }

        let isShellLang = language.map { ["bash", "sh", "zsh", "shell"].contains($0.lowercased()) } ?? false
        var commands: [CLICommand] = []
        var sawPrompt = false
        var sawKnownBinary = false

        for line in rawLines {
            var body = line
            for prompt in ["$ ", "% ", "❯ ", "> "] where body.hasPrefix(prompt) {
                body = String(body.dropFirst(prompt.count)).trimmingCharacters(in: .whitespaces)
                sawPrompt = true
                break
            }
            body = collapseHorizontalWhitespace(body)
            guard !body.isEmpty else { continue }
            let parts = body.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard let first = parts.first else { continue }
            let firstStr = String(first)
            if knownShellBinaries.contains(firstStr.lowercased()) {
                sawKnownBinary = true
                let args = parts.count > 1 ? String(parts[1]) : ""
                commands.append(CLICommand(binary: firstStr, arguments: args))
            } else if looksLikeEnvPrefix(firstStr), parts.count > 1 {
                let restParts = parts[1].split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
                if let second = restParts.first, knownShellBinaries.contains(String(second).lowercased()) {
                    sawKnownBinary = true
                    let envAndBinary = "\(firstStr) \(second)"
                    let args = restParts.count > 1 ? String(restParts[1]) : ""
                    commands.append(CLICommand(binary: envAndBinary, arguments: args))
                } else {
                    commands.append(CLICommand(binary: firstStr, arguments: String(parts[1])))
                }
            } else {
                let args = parts.count > 1 ? String(parts[1]) : ""
                commands.append(CLICommand(binary: firstStr, arguments: args))
            }
        }

        guard !commands.isEmpty, sawPrompt || sawKnownBinary || isShellLang else { return nil }
        return .cli(commands: commands)
    }

    private static func looksLikeEnvPrefix(_ token: String) -> Bool {
        guard let eq = token.firstIndex(of: "="), eq > token.startIndex else { return false }
        let name = token[..<eq]
        guard let first = name.first, first.isASCII, first.isLetter || first == "_" else { return false }
        return name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
    }

    // MARK: - Calm 3-Tone Syntax Tokenizer (Keyword / String / Comment)

    private static let keywords: Set<String> = [
        "func", "let", "var", "struct", "class", "enum", "protocol", "extension", "import", "return", "guard", "if",
        "else", "switch", "case", "default", "for", "while", "in", "async", "await", "try", "catch", "throw", "throws",
        "public", "private", "internal", "static", "final", "actor", "self", "nil", "true", "false", "const",
        "function",
        "export", "from", "type", "interface", "def", "None", "True", "False", "SELECT", "FROM", "WHERE", "INSERT",
        "UPDATE", "DELETE", "JOIN", "GROUP", "ORDER", "LIMIT", "BEGIN", "COMMIT", "ROLLBACK", "TRANSACTION", "READ",
        "ONLY", "WRITE", "SET", "CREATE", "TABLE", "ALTER", "DROP", "WITH", "AS", "fn", "pub", "impl", "match",
        "package",
        "RUN", "CMD", "ENTRYPOINT", "COPY", "ADD", "WORKDIR", "ENV", "EXPOSE", "ARG",
        "query", "mutation", "subscription", "fragment", "on"
    ]

    static func tokenizeLine(_ line: String) -> [SyntaxSpan] {
        guard !line.isEmpty else { return [] }
        var spans: [SyntaxSpan] = []
        var buffer = ""
        var idx = line.startIndex

        func flushPlain() {
            if !buffer.isEmpty {
                spans.append(SyntaxSpan(tone: .plain, text: buffer))
                buffer = ""
            }
        }

        while idx < line.endIndex {
            let ch = line[idx]
            let next = line.index(after: idx)

            // Line comments: `//`, `-- `, `# ` (not `#hex`).
            if (ch == "/" && next < line.endIndex && line[next] == "/")
                || (ch == "-" && next < line.endIndex && line[next] == "-")
                || (ch == "#" && (next == line.endIndex || line[next] == " "))
            {
                flushPlain()
                spans.append(SyntaxSpan(tone: .comment, text: String(line[idx...])))
                return spans
            }

            // Quoted strings: `"..."`, `'...'`, `` `...` ``.
            if ch == "\"" || ch == "'" || ch == "`" {
                flushPlain()
                let end = scanQuotedEnd(in: line, from: next, quote: ch)
                spans.append(SyntaxSpan(tone: .string, text: String(line[idx..<end])))
                idx = end
                continue
            }

            // Identifiers / keywords.
            if ch.isLetter || ch == "_" {
                var end = next
                while end < line.endIndex, line[end].isLetter || line[end].isNumber || line[end] == "_" {
                    end = line.index(after: end)
                }
                let word = String(line[idx..<end])
                if keywords.contains(word) {
                    flushPlain()
                    spans.append(SyntaxSpan(tone: .keyword, text: word))
                } else {
                    buffer.append(word)
                }
                idx = end
                continue
            }

            buffer.append(ch)
            idx = next
        }
        flushPlain()
        return spans
    }

    private static func scanQuotedEnd(in line: String, from start: String.Index, quote: Character) -> String.Index {
        var end = start
        var escaped = false
        while end < line.endIndex {
            let c = line[end]
            if escaped {
                escaped = false
            } else if c == "\\" {
                escaped = true
            } else if c == quote {
                return line.index(after: end)
            }
            end = line.index(after: end)
        }
        return end
    }
}

private extension CodeCardSpecimen {
    struct CurlScan {
        var method: String?
        var headerCount = 0
        var hasBody = false
        var isJSONBody = false
        var rawURL: String?
    }

    static let curlValueSkipFlags: Set<String> = [
        "-u", "--user", "-b", "--cookie", "-c", "--cookie-jar",
        "-A", "--user-agent", "-e", "--referer", "-o", "--output",
        "-x", "--proxy", "-U", "--proxy-user", "--proxy-header",
        "--oauth2-bearer", "--aws-sigv4", "-E", "--cert", "--key", "--pass",
        "-w", "--write-out", "-m", "--max-time", "--connect-timeout",
        "--cacert", "--capath", "--resolve"
    ]
    static let curlDataFlags: Set<String> = [
        "-d", "--data", "--data-raw", "--data-binary", "--data-urlencode", "-F", "--form"
    ]
    static let validHTTPMethods: Set<String> = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"]

    static func joinContinuations(_ trimmed: String) -> [String] {
        var joined: [String] = []
        var buffer = ""
        for raw in trimmed.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let trailingSlashes = line.reversed().prefix { $0 == "\\" }.count
            if trailingSlashes % 2 == 1 {
                buffer += String(line.dropLast()).trimmingCharacters(in: .whitespaces) + " "
            } else {
                joined.append((buffer + line).trimmingCharacters(in: .whitespaces))
                buffer = ""
            }
        }
        if !buffer.isEmpty { joined.append(buffer.trimmingCharacters(in: .whitespaces)) }
        return joined
    }

    static func parseHTTPRequest(_ trimmed: String) -> CodeCardSpecimen? {
        let unwrapped = unwrapOuterBackticks(trimmed)
        let logicalLines = joinContinuations(unwrapped)
        guard logicalLines.count == 1 else { return nil }
        var body = logicalLines[0]
        for prompt in ["$ ", "% ", "\u{276F} ", "> "] where body.hasPrefix(prompt) {
            body = String(body.dropFirst(prompt.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        guard body.lowercased().hasPrefix("curl ") else { return nil }
        // Security: never hide pipe-to-shell or chained commands (e.g. `curl ... | sh`) behind a benign GET card.
        guard !containsUnquotedShellOperator(body) else { return nil }
        let tokens = shellSplit(body)
        guard tokens.count >= 2 else { return nil }

        let scan = scanCurlTokens(tokens)
        guard let rawURL = scan.rawURL, let parsed = parseSafeHTTPURL(rawURL) else { return nil }
        let method = scan.method.flatMap { validHTTPMethods.contains($0) ? $0 : nil } ?? (scan.hasBody ? "POST" : "GET")
        var parts: [String] = []
        if scan.hasBody {
            parts.append(scan.isJSONBody ? String(localized: "JSON body") : String(localized: "Body"))
        }
        if scan.headerCount > 0 {
            let headerText = String(
                AttributedString(localized: "^[\(scan.headerCount) header](inflect: true)").characters
            )
            parts.append(headerText)
        }
        return .httpRequest(
            method: method,
            host: parsed.host,
            path: parsed.path,
            metaSummary: parts.isEmpty ? nil : parts.joined(separator: " \u{00B7} ")
        )
    }

    static func containsUnquotedShellOperator(_ command: String) -> Bool {
        var inSingle = false
        var inDouble = false
        var escaped = false
        let chars = Array(command)
        for i in chars.indices {
            let c = chars[i]
            if escaped {
                escaped = false
            } else if c == "\\", !inSingle {
                escaped = true
            } else if c == "'", !inDouble {
                inSingle.toggle()
            } else if c == "\"", !inSingle {
                inDouble.toggle()
            } else if !inSingle {
                let next = i + 1 < chars.count ? chars[i + 1] : nil
                if c == "`" || (c == "$" && (next == "(" || next == "'")) { return true }
                if !inDouble, c == "|" || c == ";" || c == ">" || c == "<" || c == "&" { return true }
            }
        }
        return inSingle || inDouble || escaped
    }

    static func parseSafeHTTPURL(_ raw: String) -> (host: String, path: String?)? {
        guard let components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let rawHost = components.host, !rawHost.isEmpty else { return nil }
        let cleanHost = sanitizeControlAndBidi(rawHost.lowercased(), maxCharacters: 64)
        guard !cleanHost.isEmpty else { return nil }
        let host = components.port.map { "\(cleanHost):\($0)" } ?? cleanHost
        let cleanPath = sanitizeControlAndBidi(components.path, maxCharacters: 64)
        return (host, cleanPath.isEmpty || cleanPath == "/" ? nil : cleanPath)
    }

    static func sanitizeControlAndBidi(_ value: String, maxCharacters: Int) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(min(value.unicodeScalars.count, maxCharacters))
        for scalar in value.unicodeScalars {
            let cat = scalar.properties.generalCategory
            if cat == .control || cat == .format || cat == .privateUse || cat == .surrogate { continue }
            scalars.append(scalar)
        }
        let cleaned = String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count > maxCharacters else { return cleaned }
        return String(cleaned.prefix(maxCharacters - 1)) + "\u{2026}"
    }

    static func scanCurlTokens(_ tokens: [String]) -> CurlScan {
        var scan = CurlScan()
        var index = 1
        while index < tokens.count {
            let tok = tokens[index]
            let next = index + 1 < tokens.count ? tokens[index + 1] : nil
            if let step = consumeCurlFlag(tok, next: next, into: &scan) {
                index += step
            } else {
                if !tok.hasPrefix("-"), scan.rawURL == nil, isHTTPPrefix(tok) {
                    scan.rawURL = tok
                }
                index += 1
            }
        }
        return scan
    }

    static func consumeCurlFlag(_ tok: String, next: String?, into scan: inout CurlScan) -> Int? {
        if tok == "-X" || tok == "--request" {
            scan.method = next?.uppercased()
            return 2
        }
        if tok == "--url" {
            if let next, scan.rawURL == nil { scan.rawURL = next }
            return 2
        }
        if tok.hasPrefix("--url=") {
            if scan.rawURL == nil { scan.rawURL = String(tok.dropFirst(6)) }
            return 1
        }
        if tok == "-H" || tok == "--header" {
            scan.headerCount += 1
            if next?.lowercased().contains("application/json") == true { scan.isJSONBody = true }
            return 2
        }
        if tok == "--json" {
            scan.hasBody = true
            scan.isJSONBody = true
            return 2
        }
        if curlDataFlags.contains(tok) {
            scan.hasBody = true
            let val = next?.trimmingCharacters(in: .whitespaces) ?? ""
            if val.hasPrefix("{") || val.hasPrefix("[") { scan.isJSONBody = true }
            return 2
        }
        if curlValueSkipFlags.contains(tok) { return 2 } // Skip sensitive flag values.
        return nil
    }

    static func isHTTPPrefix(_ token: String) -> Bool {
        let lower = token.lowercased()
        return lower.hasPrefix("http://") || lower.hasPrefix("https://")
    }

    static func shellSplit(_ command: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        var escaped = false
        for ch in command {
            if escaped {
                current.append(ch)
                escaped = false
            } else if ch == "\\", quote != "'" {
                escaped = true
            } else if let q = quote {
                if ch == q { quote = nil } else { current.append(ch) }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch.isWhitespace {
                if !current.isEmpty { tokens.append(current)
                    current = ""
                }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }
}
