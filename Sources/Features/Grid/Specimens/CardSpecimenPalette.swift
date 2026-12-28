// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Calm, WCAG-verified 3-tone syntax and semantic diff palette shared across macOS card specimens.
/// Every hex pair achieves ≥ 4.5:1 contrast on all 4 `AppTheme` card surfaces in Light and Dark modes.
enum CardSpecimenPalette {
    static func stringHex(dark: Bool) -> String {
        dark ? "E8B87D" : "8B4513"
    }

    static func commentHex(dark: Bool, increaseContrast: Bool) -> String {
        if increaseContrast {
            return dark ? "C6CFCB" : "494E4B"
        }
        return dark ? "9AA39E" : "5C635F"
    }

    static func diffAddedHex(dark: Bool) -> String {
        dark ? "6DD08C" : "1B7A40"
    }

    static func diffRemovedHex(dark: Bool) -> String {
        dark ? "FF857C" : "B8322E"
    }

    private static let stringLight = Color(hex: "8B4513") ?? Color.orange
    private static let stringDark = Color(hex: "E8B87D") ?? Color.orange
    private static let commentLight = Color(hex: "5C635F") ?? Color.secondary
    private static let commentDark = Color(hex: "9AA39E") ?? Color.secondary
    private static let commentLightHC = Color(hex: "494E4B") ?? Color.secondary
    private static let commentDarkHC = Color(hex: "C6CFCB") ?? Color.secondary
    private static let diffAddedLight = Color(hex: "1B7A40") ?? Color.green
    private static let diffAddedDark = Color(hex: "6DD08C") ?? Color.green
    private static let diffRemovedLight = Color(hex: "B8322E") ?? Color.red
    private static let diffRemovedDark = Color(hex: "FF857C") ?? Color.red

    static func syntaxColor(
        for tone: CodeCardSpecimen.SyntaxTone,
        accent: Color,
        dark: Bool,
        increaseContrast: Bool
    )
    -> Color {
        switch tone {
        case .plain:
            Color.primary.opacity(increaseContrast ? 1.0 : 0.90)
        case .keyword:
            accent
        case .string:
            dark ? stringDark : stringLight
        case .comment:
            increaseContrast ? (dark ? commentDarkHC : commentLightHC) : (dark ? commentDark : commentLight)
        }
    }

    static func diffAdded(dark: Bool) -> Color {
        dark ? diffAddedDark : diffAddedLight
    }

    static func diffRemoved(dark: Bool) -> Color {
        dark ? diffRemovedDark : diffRemovedLight
    }

    static func httpMethodColor(for method: String, accent: Color, dark: Bool) -> Color {
        switch method.uppercased() {
        case "GET", "HEAD", "OPTIONS": diffAdded(dark: dark)
        case "PUT", "PATCH": dark ? stringDark : stringLight
        case "DELETE": diffRemoved(dark: dark)
        default: accent
        }
    }

    private static let languageLabels: [String: String] = [
        "json": "JSON", "sql": "SQL", "html": "HTML", "css": "CSS", "scss": "SCSS",
        "yaml": "YAML", "yml": "YAML", "xml": "XML", "svg": "SVG", "toml": "TOML",
        "ts": "TypeScript", "typescript": "TypeScript",
        "js": "JavaScript", "javascript": "JavaScript",
        "jsx": "JSX", "tsx": "TSX", "cpp": "C++", "c++": "C++",
        "objc": "Obj-C", "objective-c": "Obj-C",
        "bash": "Shell", "sh": "Shell", "zsh": "Shell", "shell": "Shell",
        "graphql": "GraphQL", "dockerfile": "Dockerfile"
    ]

    /// Proper casing for detected code language names shown in the card foot line (C4).
    static func languageLabel(_ raw: String) -> String {
        languageLabels[raw.lowercased()] ?? raw.capitalized
    }
}
