// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Calm, WCAG-verified 3-tone syntax and semantic diff palette shared across iOS/iPadOS, Keyboard, and AutoFill cards.
enum MobileCardSpecimenPalette {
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
    private static let extRedLight = Color(hex: "C62828") ?? .red
    private static let extRedDark = Color(hex: "FF857C") ?? .red
    private static let extPurpleLight = Color(hex: "7A3FC0") ?? .purple
    private static let extPurpleDark = Color(hex: "C08BFF") ?? .purple
    private static let extOrangeLight = Color(hex: "BD4F00") ?? .orange
    private static let extOrangeDark = Color(hex: "FF9F5A") ?? .orange
    private static let extYellowLight = Color(hex: "7A5F00") ?? .yellow
    private static let extYellowDark = Color(hex: "E3C04A") ?? .yellow
    private static let extGreenLight = Color(hex: "2F7A49") ?? .green
    private static let extGreenDark = Color(hex: "6DBE85") ?? .green
    private static let extBlueLight = Color(hex: "0B5FD8") ?? .blue
    private static let extBlueDark = Color(hex: "5EA3FF") ?? .blue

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

    private static let dynamicScales: [DynamicTypeSize: CGFloat] = [
        .xSmall: 0.85, .small: 0.90, .medium: 0.95, .large: 1.0,
        .xLarge: 1.08, .xxLarge: 1.16, .xxxLarge: 1.24,
        .accessibility1: 1.30, .accessibility2: 1.36, .accessibility3: 1.42,
        .accessibility4: 1.48, .accessibility5: 1.54
    ]

    /// Scales a point size for `AttributedString` runs in line with SwiftUI's `DynamicTypeSize`, capped so card bodies
    /// stay larger than their footer without overflowing fixed-height tiles at AX5.
    static func dynamicPoints(_ base: CGFloat, for typeSize: DynamicTypeSize, maxScale: CGFloat = 1.35) -> CGFloat {
        base * min(dynamicScales[typeSize] ?? 1.0, maxScale)
    }

    static func fileExtensionTint(for ext: String, dark: Bool) -> Color {
        switch ext.uppercased() {
        case "PDF": dark ? extRedDark : extRedLight
        case "PNG", "JPG", "JPEG", "HEIC", "WEBP", "SVG", "GIF", "FIG", "PSD", "SKETCH":
            dark ? extPurpleDark : extPurpleLight
        case "MP4", "MOV", "M4V", "MKV", "WEBM", "MP3", "M4A", "WAV", "FLAC":
            dark ? extOrangeDark : extOrangeLight
        case "ZIP", "TAR", "GZ", "DMG", "PKG", "7Z":
            dark ? extYellowDark : extYellowLight
        case "SWIFT", "TS", "JS", "PY", "RS", "GO", "JSON", "YAML", "YML", "MD":
            dark ? extGreenDark : extGreenLight
        default:
            dark ? extBlueDark : extBlueLight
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

    static func languageLabel(_ raw: String) -> String {
        languageLabels[raw.lowercased()] ?? raw.capitalized
    }
}
