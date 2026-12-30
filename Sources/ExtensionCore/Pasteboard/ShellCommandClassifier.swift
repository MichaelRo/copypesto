// SPDX-License-Identifier: MIT
import Foundation

/// Bounded linear-time classifier for single- and multi-line shell commands.
/// Requires BOTH a curated lowercase CLI binary AND structural shell evidence (flags, `KEY=VAL`, pipes/redirects,
/// explicit paths/URLs, or known subcommands) plus a negative English sentence guard so prose like
/// `"make sure you call mom"` or `"cd player"` never false-positives.
public enum ShellCommandClassifier {
    private static let maxLines = 8
    private static let maxLength = 4000

    private static let knownBinaries: Set<String> = [
        "git", "curl", "wget", "ssh", "scp", "rsync", "brew", "npm", "npx", "pnpm", "yarn", "bun", "deno",
        "cargo", "python", "python3", "pip", "pip3", "pytest", "uv", "docker", "kubectl", "helm", "terraform",
        "xcodebuild", "xcrun", "swift", "gh", "make", "cd", "ls", "rg", "grep", "find", "sed", "awk", "jq",
        "tar", "chmod", "chown", "mkdir", "rm", "cp", "mv", "cat", "lsof", "pbcopy", "pbpaste", "psql",
        "sqlite3", "redis-cli", "ffmpeg", "wrangler", "cf", "go", "node", "ollama", "tart", "launchctl",
        "defaults", "codesign", "openssl"
    ]

    private static let wrapperBinaries: Set<String> = ["sudo", "env", "nohup", "time"]

    private static let knownSubcommands: [String: Set<String>] = [
        "git": [
            "status", "diff", "log", "commit", "push", "pull", "checkout", "switch", "branch", "rebase",
            "merge", "stash", "clone", "add", "reset", "worktree", "fetch", "tag", "cherry-pick", "bisect",
            "init", "remote", "show", "rev-parse", "clean", "restore"
        ],
        "xcrun": ["devicectl", "simctl", "notarytool", "stapler", "altool", "xctrace", "swift", "clang"],
        "brew": ["install", "upgrade", "uninstall", "update", "list", "info", "search", "tap", "services", "doctor"],
        "docker": ["run", "build", "ps", "compose", "exec", "logs", "pull", "push", "images", "stop", "rm", "volume"],
        "kubectl": ["get", "apply", "delete", "describe", "logs", "exec", "config", "port-forward", "rollout"],
        "swift": ["build", "test", "run", "package", "format"],
        "go": ["build", "test", "run", "mod", "get", "fmt", "vet", "install"],
        "cargo": ["build", "run", "test", "check", "clippy", "fmt", "add", "update", "doc"],
        "npm": ["install", "run", "test", "ci", "build", "start", "exec", "init", "publish"],
        "pnpm": ["install", "run", "test", "build", "add", "dlx"],
        "yarn": ["install", "add", "run", "test", "build"],
        "gh": ["pr", "issue", "repo", "run", "workflow", "release", "auth", "api"],
        "tart": ["run", "clone", "list", "stop", "delete", "ip", "get", "set"]
    ]

    private static let envAssignRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^[A-Za-z_][A-Za-z0-9_]*=(?:"[^"\n]*"|'[^'\n]*'|[^\s]+)$"#
    )
    private static let shortFlagRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^-[A-Za-z]{1,6}$"#
    )
    private static let longFlagRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^--[a-z][a-z0-9-]+(?:=.*)?$"#
    )

    /// Unwraps a single pair of enclosing single backticks on a single-line string (not triple backticks, no interior
    /// backticks). Used strictly for detection and display; never mutates stored bytes.
    public static func unwrapSingleBackticks(_ trimmed: String) -> String {
        guard trimmed.count >= 4,
              !trimmed.contains(where: \.isNewline),
              trimmed.hasPrefix("`"), trimmed.hasSuffix("`"),
              !trimmed.hasPrefix("```") else { return trimmed }
        let inner = String(trimmed.dropFirst().dropLast())
        guard !inner.contains("`") else { return trimmed }
        return inner.trimmingCharacters(in: .whitespaces)
    }

    public static func isShellCommand(_ trimmed: String) -> Bool {
        guard !trimmed.isEmpty, trimmed.utf8.count <= maxLength else { return false }
        let candidate = unwrapSingleBackticks(trimmed)
        let logicalLines = joinContinuations(candidate)
        guard !logicalLines.isEmpty, logicalLines.count <= maxLines else { return false }

        var matchedLines = 0
        for line in logicalLines {
            if isShellLine(line) {
                matchedLines += 1
            } else {
                return false
            }
        }
        return matchedLines > 0
    }

    private static func joinContinuations(_ text: String) -> [String] {
        var result: [String] = []
        var buffer = ""
        for raw in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasSuffix("\\"), line.count > 1, !line.hasSuffix("\\\\") {
                buffer += String(line.dropLast()).trimmingCharacters(in: .whitespaces) + " "
            } else {
                result.append((buffer + line).trimmingCharacters(in: .whitespaces))
                buffer = ""
                if result.count > maxLines { return [] }
            }
        }
        if !buffer.isEmpty { result.append(buffer.trimmingCharacters(in: .whitespaces)) }
        return result
    }

    private static func isShellLine(_ rawLine: String) -> Bool {
        var line = rawLine
        var hadPrompt = false
        for prompt in ["$ ", "% ", "\u{276F} "] where line.hasPrefix(prompt) {
            let rest = String(line.dropFirst(prompt.count)).trimmingCharacters(in: .whitespaces)
            // Reject currency / percentage amounts like `$ 50` or `% 100`.
            guard let first = rest.first, first.isLetter || first == "_" || first == "/" || first == "." else {
                return false
            }
            line = rest
            hadPrompt = true
            break
        }
        if endsWithProseSentencePunctuation(line) { return false }

        let tokens = tokenize(line)
        guard !tokens.isEmpty else { return false }

        var idx = 0
        var hadEnvPrefix = false
        while idx < tokens.count, isEnvAssignment(tokens[idx]) {
            hadEnvPrefix = true
            idx += 1
        }
        while idx < tokens.count, wrapperBinaries.contains(tokens[idx]) {
            idx += 1
            while idx < tokens.count, isShortOrLongFlag(tokens[idx]) {
                idx += 1
            }
        }
        guard idx < tokens.count else { return false }

        let binary = tokens[idx]
        guard knownBinaries.contains(binary) else { return false }
        let args = Array(tokens.dropFirst(idx + 1))

        if binary == "cd" {
            return isValidCD(args)
        }
        if binary == "make" {
            return isValidMake(args, hadEnvPrefix: hadEnvPrefix, hadPrompt: hadPrompt)
        }
        if hadPrompt || hadEnvPrefix {
            return true
        }
        return hasStructuralEvidence(binary: binary, args: args, rawLine: line)
    }

    private static func stripOuterQuotes(_ token: String) -> String {
        guard token.count >= 2,
              let first = token.first,
              first == "\"" || first == "'",
              token.last == first else { return token }
        return String(token.dropFirst().dropLast())
    }

    private static func isValidCD(_ args: [String]) -> Bool {
        guard args.count == 1 else { return false }
        let target = stripOuterQuotes(args[0])
        if target == "-" || target == "~" || target == ".." { return true }
        if target.hasPrefix("/") || target.hasPrefix("./") || target.hasPrefix("../") || target.hasPrefix("~/") {
            return true
        }
        if target.hasPrefix("$"), target.count >= 2,
           let second = target.dropFirst().first, second.isLetter || second == "_"
        {
            return true
        }
        return false
    }

    private static func isValidMake(_ args: [String], hadEnvPrefix: Bool, hadPrompt: Bool) -> Bool {
        if hadEnvPrefix || hadPrompt { return true }
        guard !args.isEmpty else { return false }
        if args.contains(where: { isShortOrLongFlag($0) || isEnvAssignment($0) }) { return true }
        if args.count == 1, args[0].contains("-") || args[0].contains("_") {
            return args[0].allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        }
        return false
    }

    private static func hasStructuralEvidence(binary: String, args: [String], rawLine: String) -> Bool {
        guard !args.isEmpty else { return false }
        if let subs = knownSubcommands[binary], subs.contains(args[0]) { return true }
        if hasUnquotedOperator(rawLine) { return true }
        for rawArg in args {
            let arg = stripOuterQuotes(rawArg)
            if isShortOrLongFlag(rawArg) { return true }
            if arg.hasPrefix("/") || arg.hasPrefix("./") || arg.hasPrefix("../") || arg.hasPrefix("~/") {
                return true
            }
            if ["curl", "wget", "git", "ssh", "scp"].contains(binary),
               arg.hasPrefix("https://") || arg.hasPrefix("http://") || arg.contains("@")
            {
                return true
            }
        }
        return false
    }

    private static func isEnvAssignment(_ token: String) -> Bool {
        guard token.contains("="), let regex = envAssignRegex else { return false }
        return regex.firstMatch(in: token, range: NSRange(token.startIndex..., in: token)) != nil
    }

    private static func isShortOrLongFlag(_ token: String) -> Bool {
        guard token.hasPrefix("-"), token.count >= 2 else { return false }
        let range = NSRange(token.startIndex..., in: token)
        if let short = shortFlagRegex, short.firstMatch(in: token, range: range) != nil { return true }
        if let long = longFlagRegex, long.firstMatch(in: token, range: range) != nil { return true }
        return false
    }

    private static func hasUnquotedOperator(_ line: String) -> Bool {
        var inSingle = false
        var inDouble = false
        var escaped = false
        let chars = Array(line)
        for i in chars.indices {
            let c = chars[i]
            if escaped { escaped = false
                continue
            }
            if c == "\\", !inSingle { escaped = true
                continue
            }
            if c == "'", !inDouble { inSingle.toggle()
                continue
            }
            if c == "\"", !inSingle { inDouble.toggle()
                continue
            }
            if inSingle || inDouble { continue }
            if c == "|" { return true }
            if c == "&", i + 1 < chars.count, chars[i + 1] == "&" { return true }
            if c == ">", i > 0, chars[i - 1] == " " || chars[i - 1] == "2" || chars[i - 1] == ">" {
                if i + 1 < chars.count, chars[i + 1] == " " || chars[i + 1] == "&" || chars[i + 1] == "/" {
                    return true
                }
            }
        }
        return false
    }

    private static func endsWithProseSentencePunctuation(_ line: String) -> Bool {
        guard let last = line.last, last == "." || last == "?" || last == "!" else { return false }
        // Don't reject paths/globs/flags ending in `.` like `cp foo .` or `./script.sh`.
        let before = line.dropLast()
        guard let prev = before.last, prev.isLetter else { return false }
        // If the final token contains `/`, `.`, or starts with `-`, it's a path/URL/flag, not a prose word.
        let lastToken = line.split(whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
        if lastToken.contains("/") || lastToken.hasPrefix("-") || lastToken.contains("://") { return false }
        // Check if last token has multiple dots (e.g. `foo.bar.`) vs simple word + sentence terminator.
        let trimmedLast = String(lastToken.dropLast())
        return trimmedLast.allSatisfy(\.isLetter)
    }

    private static func tokenize(_ line: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        var escaped = false
        for ch in line {
            if escaped {
                current.append(ch)
                escaped = false
            } else if ch == "\\", quote != "'" {
                current.append(ch)
                escaped = true
            } else if let q = quote {
                current.append(ch)
                if ch == q { quote = nil }
            } else if ch == "\"" || ch == "'" {
                quote = ch
                current.append(ch)
            } else if ch.isWhitespace {
                if !current.isEmpty {
                    tokens.append(current)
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
