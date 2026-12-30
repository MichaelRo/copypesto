// SPDX-License-Identifier: MIT
import Foundation

/// Cleans copied terminal commands by stripping leading shell prompts (`$ `, `% `, `❯ `) and joining trailing `\`
/// line continuations so the command pastes cleanly into a shell. Returns `nil` when the text is not a shell command
/// needing cleanup so ordinary text and code clips do not show the option.
public enum ShellCommandCleaner {
    private static let prompts = ["$ ", "% ", "\u{276F} "]

    public static func cleaned(_ text: String) -> String? {
        guard hasCandidateByte(text) else { return nil }
        var normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var changed = false
        if let unwrapped = stripBacktickWrapper(normalized) {
            normalized = unwrapped
            changed = true
        }
        let rawLines = normalized.components(separatedBy: "\n")
        var commands: [String] = []
        var buffer = ""

        for rawLine in rawLines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if !buffer.isEmpty {
                    commands.append(buffer.trimmingCharacters(in: .whitespaces))
                    buffer = ""
                }
                continue
            }
            var body = trimmed
            if buffer.isEmpty {
                for prompt in prompts where body.hasPrefix(prompt) {
                    let stripped = String(body.dropFirst(prompt.count)).trimmingCharacters(in: .whitespaces)
                    if !stripped.isEmpty {
                        body = stripped
                        changed = true
                    }
                    break
                }
            }
            if body.hasSuffix("\\"), body.count > 1, !body.hasSuffix("\\\\") {
                let withoutSlash = String(body.dropLast()).trimmingCharacters(in: .whitespaces)
                if !withoutSlash.isEmpty {
                    buffer += buffer.isEmpty ? withoutSlash : " " + withoutSlash
                    changed = true
                }
            } else {
                let full = buffer.isEmpty ? body : buffer + " " + body
                commands.append(full.trimmingCharacters(in: .whitespaces))
                buffer = ""
            }
        }
        if !buffer.isEmpty {
            commands.append(buffer.trimmingCharacters(in: .whitespaces))
        }
        guard changed, !commands.isEmpty else { return nil }
        let result = commands.joined(separator: "\n")
        return result == text ? nil : result
    }

    private static func stripBacktickWrapper(_ normalized: String) -> String? {
        let trimmedWhole = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedWhole.count >= 4,
              !trimmedWhole.contains("\n"),
              trimmedWhole.hasPrefix("`"), trimmedWhole.hasSuffix("`"),
              !trimmedWhole.hasPrefix("```"),
              ShellCommandClassifier.isShellCommand(trimmedWhole) else { return nil }
        let inner = String(trimmedWhole.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        return !inner.isEmpty && !inner.contains("`") ? inner : nil
    }

    /// Fast reject over raw UTF-8 bytes: none of `$`, `%`, `\`, `` ` ``, or `❯` (0xE2 lead byte) means
    /// no prompt, line continuation, or backtick wrapper can match, avoiding whole-document String churn.
    private static func hasCandidateByte(_ text: String) -> Bool {
        text.utf8.contains { $0 == 0x24 || $0 == 0x25 || $0 == 0x5C || $0 == 0x60 || $0 == 0xE2 }
    }
}
