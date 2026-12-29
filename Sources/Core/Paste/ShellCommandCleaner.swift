// SPDX-License-Identifier: MIT
import Foundation

/// Cleans copied terminal commands by stripping leading shell prompts (`$ `, `% `, `❯ `) and joining trailing `\`
/// line continuations so the command pastes cleanly into a shell. Returns `nil` when the text is not a shell command
/// needing cleanup so ordinary text and code clips do not show the option.
public enum ShellCommandCleaner {
    private static let prompts = ["$ ", "% ", "\u{276F} "]

    public static func cleaned(_ text: String) -> String? {
        var normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var changed = false
        let trimmedWhole = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedWhole.count >= 4,
           !trimmedWhole.contains("\n"),
           trimmedWhole.hasPrefix("`"), trimmedWhole.hasSuffix("`"),
           !trimmedWhole.hasPrefix("```"),
           ShellCommandClassifier.isShellCommand(trimmedWhole)
        {
            let inner = String(trimmedWhole.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
            if !inner.isEmpty, !inner.contains("`") {
                normalized = inner
                changed = true
            }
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
}
