// SPDX-License-Identifier: MIT
import Foundation

/// When a card whose text or secrecy changed in the storage actor can be drawn again: once the main context's copy of
/// every changed clip holds a new `drawnKey`. `current` returns nil for a clip that is gone, which never holds anything
/// up.
public enum TextArrival {
    public static func hasArrived(_ old: [UUID: String], current: (UUID) -> String?) -> Bool {
        old.allSatisfy { id, hash in current(id).map { $0 != hash } ?? true }
    }

    /// What a card is redrawn for: its text, secrecy, sealed metadata nonce, pin, hotkey slot, collection, and expiry.
    /// `analysisPending` and `byteSize` are passed directly into `ClipboardCard`'s `Equatable` inputs so in-place
    /// verdict/GIF updates redraw the card without destroying its `@State` identity.
    public static func drawnKey(of item: ClipboardItem) -> String {
        [
            item.contentHash,
            item.sensitivityRaw ?? "",
            item.detectedLanguage ?? "",
            item.metadataNonce?.base64EncodedString() ?? "",
            item.isNSFW ? "1" : "0",
            item.isPinned ? "1" : "0",
            item.pinnedHotkeyIndex.map(String.init) ?? "",
            item.collectionID?.uuidString ?? "",
            item.expiresAt.map { String($0.timeIntervalSinceReferenceDate) } ?? ""
        ].joined(separator: "\u{1F}")
    }

    /// Zero-allocation hash of every visual redraw input for `ClipboardCard.drawnStateHash` (P1-2).
    public static func drawnHash(of item: ClipboardItem) -> Int {
        var hasher = Hasher()
        hasher.combine(item.contentHash)
        hasher.combine(item.sensitivityRaw)
        hasher.combine(item.detectedLanguage)
        hasher.combine(item.metadataNonce)
        hasher.combine(item.isNSFW)
        hasher.combine(item.isPinned)
        hasher.combine(item.pinnedHotkeyIndex)
        hasher.combine(item.collectionID)
        hasher.combine(item.expiresAt?.timeIntervalSinceReferenceDate)
        return hasher.finalize()
    }
}
