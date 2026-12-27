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
            Color(hex: stringHex(dark: dark)) ?? Color.orange
        case .comment:
            Color(hex: commentHex(dark: dark, increaseContrast: increaseContrast)) ?? Color.secondary
        }
    }

    static func diffAdded(dark: Bool) -> Color {
        Color(hex: diffAddedHex(dark: dark)) ?? Color.green
    }

    static func diffRemoved(dark: Bool) -> Color {
        Color(hex: diffRemovedHex(dark: dark)) ?? Color.red
    }

    static func httpMethodColor(for method: String, accent: Color, dark: Bool) -> Color {
        switch method.uppercased() {
        case "GET", "HEAD", "OPTIONS": diffAdded(dark: dark)
        case "PUT", "PATCH": Color(hex: stringHex(dark: dark)) ?? Color.orange
        case "DELETE": diffRemoved(dark: dark)
        default: accent
        }
    }

    /// Soft 15% family tint for file extension micro-tags (C8).
    static func fileExtensionTint(for ext: String, dark: Bool) -> Color {
        switch ext.uppercased() {
        case "PDF": Color(hex: dark ? "FF857C" : "C62828") ?? .red
        case "PNG", "JPG", "JPEG", "HEIC", "WEBP", "SVG", "GIF", "FIG", "PSD", "SKETCH":
            Color(hex: dark ? "C08BFF" : "7A3FC0") ?? .purple
        case "MP4", "MOV", "M4V", "MKV", "WEBM", "MP3", "M4A", "WAV", "FLAC":
            Color(hex: dark ? "FF9F5A" : "BD4F00") ?? .orange
        case "ZIP", "TAR", "GZ", "DMG", "PKG", "7Z":
            Color(hex: dark ? "E3C04A" : "7A5F00") ?? .yellow
        case "SWIFT", "TS", "JS", "PY", "RS", "GO", "JSON", "YAML", "YML", "MD":
            Color(hex: dark ? "6DBE85" : "2F7A49") ?? .green
        default:
            Color(hex: dark ? "5EA3FF" : "0B5FD8") ?? .blue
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
        "graphql": "GraphQL"
    ]

    /// Proper casing for detected code language names shown in the card foot line (C4).
    static func languageLabel(_ raw: String) -> String {
        languageLabels[raw.lowercased()] ?? raw.capitalized
    }
}
