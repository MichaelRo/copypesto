// SPDX-License-Identifier: MIT
import Foundation

public enum ClipText {
    /// The clip's whole text: its decrypted blob, or its preview when it has none (an old snippet).
    /// Returns `nil` when a blob is present but fails to decrypt, so callers never fall back to the 500-char preview.
    public static func full(of item: ClipboardItem) -> String? {
        guard let blob = item.blob else { return item.displayPreviewText }
        return blob.decryptedText()
    }
}

public enum ClipJoin {
    public struct Joined: Sendable, Equatable {
        public let text: String
        public let isProtected: Bool
        public let leftOut: Int

        public init(text: String, isProtected: Bool, leftOut: Int) {
            self.text = text
            self.isProtected = isProtected
            self.leftOut = leftOut
        }
    }

    /// Several clips joined cleanly, protected (kept off Universal Clipboard) when any of them is a secret.
    /// Single-line clips (ignoring trailing `\r`/`\n`) join with `"\n"` so Markdown bullets, URLs, and lists stay
    /// compact; when any clip spans multiple lines they join with `"\n\n"` so paragraphs stay distinct.
    /// Nil unless there are at least two. Paste All / Copy All uses this text; no clip is created. Stops at
    /// `maxBytes`: a clip that would pass it, and every one after it, is left out and counted without being read
    /// (the size is stored with the clip), so selecting many large clips does not decrypt them all on the main thread.
    public static func join(
        _ items: [ClipboardItem], maxBytes: Int = ClipSizePolicy.maxTextBytes
    )
    -> Joined? {
        guard items.count > 1 else { return nil }
        var kept: [ClipboardItem] = []
        var total = 0
        for item in items {
            let separator = kept.isEmpty ? 0 : 2
            if !kept.isEmpty, total + separator + item.byteSize > maxBytes { break }
            total += separator + item.byteSize
            kept.append(item)
        }
        var parts: [String] = []
        parts.reserveCapacity(kept.count)
        for item in kept {
            guard let text = ClipText.full(of: item) else { return nil }
            parts.append(text)
        }
        let hasMultiLine = parts.contains { part in
            var end = part.endIndex
            while end > part.startIndex {
                let prev = part.index(before: end)
                let ch = part[prev]
                if ch == "\n" || ch == "\r" || ch == "\r\n" {
                    end = prev
                } else {
                    break
                }
            }
            return part[..<end].contains(where: \.isNewline)
        }
        let separator = hasMultiLine ? "\n\n" : "\n"
        return Joined(
            text: parts.joined(separator: separator),
            isProtected: kept.contains { $0.sensitivityRaw != nil || $0.analysisPending },
            leftOut: items.count - kept.count
        )
    }
}
