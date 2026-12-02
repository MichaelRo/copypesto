// SPDX-License-Identifier: MIT
import Foundation

/// When a card whose text or secrecy changed in the storage actor can be drawn again: once the main context's copy of
/// every changed clip holds a new `drawnKey`. `current` returns nil for a clip that is gone, which never holds anything
/// up.
public enum TextArrival {
    public static func hasArrived(_ old: [UUID: String], current: (UUID) -> String?) -> Bool {
        old.allSatisfy { id, hash in current(id).map { $0 != hash } ?? true }
    }

    /// What a card is redrawn for: its text (the content hash) and whether it is a secret, which Treat as Secret and
    /// Not a Secret change without changing the text (ADR 0090).
    public static func drawnKey(of item: ClipboardItem) -> String {
        item.contentHash + "\u{1F}" + (item.sensitivityRaw ?? "")
    }
}
