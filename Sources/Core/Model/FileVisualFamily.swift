// SPDX-License-Identifier: MIT
import Foundation

/// Visual document family for file clip cards across macOS, iOS, iPadOS, Keyboard, Widgets, and the website demo.
public enum FileVisualFamily: String, Equatable, Hashable, CaseIterable, Sendable {
    case pdf
    case code
    case document
    case spreadsheet
    case presentation
    case imageDesign
    case video
    case audio
    case archive
    case generic
}

/// Interior micro-motif refinement for families with two recognizable sub-genres (e.g. `{ }` config vs `< >` code).
public enum FileIconMotifVariant: String, Equatable, Hashable, Sendable {
    case standard
    case braces
    case vector
}

/// Resolved visual icon silhouette for a file clip: a single stationery sheet, an archival folder, or a fanned stack.
public enum FileVisualKind: Equatable, Sendable {
    case single(family: FileVisualFamily, extensionLabel: String?, variant: FileIconMotifVariant)
    case folder
    case stack(count: Int)
}

public extension FileClip {
    private static let codeBracesExtensions: Set<String> = ["json", "yaml", "yml", "toml", "plist", "ini", "env"]
    private static let codeSourceExtensions: Set<String> = [
        "xml", "swift", "ts", "tsx", "js", "jsx", "py", "rs", "go", "rb",
        "sh", "zsh", "bash", "sql", "html", "htm", "css", "scss", "c", "cpp", "h", "hpp", "java", "kt", "graphql"
    ]
    private static let documentExtensions: Set<String> = [
        "doc", "docx", "pages", "rtf", "txt", "md", "markdown", "odt", "epub", "textclipping"
    ]
    private static let spreadsheetExtensions: Set<String> = ["xls", "xlsx", "numbers", "csv", "tsv", "ods"]
    private static let presentationExtensions: Set<String> = ["ppt", "pptx", "key", "keynote", "odp"]
    private static let imageRasterExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "webp", "gif", "tiff", "bmp"]
    private static let imageVectorExtensions: Set<String> = ["svg", "fig", "sketch", "psd", "ai", "xd", "eps"]
    private static let videoFileExtensions: Set<String> = ["mp4", "mov", "m4v", "mkv", "avi", "webm", "mts", "hevc"]
    private static let audioFileExtensions: Set<String> = [
        "mp3", "m4a", "wav", "flac", "aac", "ogg", "aiff", "opus", "midi", "mid"
    ]
    private static let archiveFileExtensions: Set<String> = [
        "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "dmg", "pkg", "iso", "ipa", "torrent"
    ]

    private static let canonicalShortLabels: [String: String] = [
        "MARKDOWN": "MD",
        "KEYNOTE": "KEY",
        "NUMBERS": "NUM",
        "TEXTCLIPPING": "TXT",
        "TORRENT": "TOR",
        "GRAPHQL": "GQL"
    ]

    /// Maps an arbitrary file extension into a crisp 1–5 character uppercase ASCII ribbon label, or `nil` when empty
    /// or non-compact so extensionless files (`Makefile`, `LICENSE`) render serene unbadged paper.
    static func canonicalExtensionLabel(for rawExtension: String) -> String? {
        let upper = rawExtension.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !upper.isEmpty else { return nil }
        if let mapped = canonicalShortLabels[upper] { return mapped }
        guard upper.count <= 5,
              upper.unicodeScalars
                  .allSatisfy({ $0.isASCII && ($0.properties.isAlphabetic || CharacterSet.decimalDigits.contains($0))
                  }) else
        {
            return nil
        }
        return upper
    }

    static func visualFamily(forExtension rawExtension: String) -> FileVisualFamily {
        let ext = rawExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ext == "pdf" { return .pdf }
        if codeBracesExtensions.contains(ext) || codeSourceExtensions.contains(ext) { return .code }
        if documentExtensions.contains(ext) { return .document }
        if spreadsheetExtensions.contains(ext) { return .spreadsheet }
        if presentationExtensions.contains(ext) { return .presentation }
        if imageRasterExtensions.contains(ext) || imageVectorExtensions.contains(ext) { return .imageDesign }
        if videoFileExtensions.contains(ext) { return .video }
        if audioFileExtensions.contains(ext) { return .audio }
        if archiveFileExtensions.contains(ext) { return .archive }
        return .generic
    }

    static func visualKind(for url: URL, isDirectory: Bool? = nil) -> FileVisualKind {
        if isDirectory ?? url.hasDirectoryPath { return .folder }
        let ext = url.pathExtension.lowercased()
        let family = visualFamily(forExtension: ext)
        let variant: FileIconMotifVariant = if codeBracesExtensions.contains(ext) {
            .braces
        } else if imageVectorExtensions.contains(ext) {
            .vector
        } else {
            .standard
        }
        return .single(family: family, extensionLabel: canonicalExtensionLabel(for: ext), variant: variant)
    }

    static func visualKind(forText text: String) -> FileVisualKind {
        let files = urls(from: text)
        if files.count > 1 { return .stack(count: files.count) }
        if let first = files.first { return visualKind(for: first) }
        return .single(family: .generic, extensionLabel: nil, variant: .standard)
    }
}
