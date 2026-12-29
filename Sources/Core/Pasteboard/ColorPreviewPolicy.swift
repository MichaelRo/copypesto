// SPDX-License-Identifier: MIT
import Foundation

/// Validates color literals for widget/UI checks and controls preview sealing. As of v1.14.0 (ADR 0002), every
/// non-empty preview — including parsed colors and masked secret previews — is sealed in `previewCiphertext` at rest.
public enum ColorPreviewPolicy {
    public static let maximumLength = 64

    /// True when `preview` is strictly a single valid color literal (`#RRGGBB`, `rgb(...)`, `oklch(...)`, etc.).
    public static func mayStoreInTheClear(_ preview: String) -> Bool {
        let trimmed = preview.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maximumLength, !trimmed.contains(where: \.isNewline) else {
            return false
        }
        return ContentClassifier.classify(text: trimmed).type == .color
    }

    /// Every non-empty preview is stored as ciphertext in `previewCiphertext`, leaving zero plaintext previews in
    /// SQLite.
    public static func sealsPreview(of _: ClipboardType, preview: String) -> Bool {
        !preview.isEmpty
    }
}
