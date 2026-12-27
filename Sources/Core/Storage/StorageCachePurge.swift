// SPDX-License-Identifier: MIT
import Foundation

/// Purges every storage- and capture-level in-memory cache that can hold decrypted or decoded clip data.
/// Called by `LockCachePurge` so `Security` depends only on `Storage` and not directly on `Pasteboard`.
enum StorageCachePurge {
    /// Nonisolated purge of every plaintext string/specimen memo — called on History Lock, Clear History,
    /// Clear Everything, Treat as Secret, text edits, undo/redo, and sync mutations.
    static func clearPlaintextMemos() {
        PreviewTextCache.shared.clear()
        CardSpecimen.clearCache()
    }

    @MainActor
    static func clearAll() {
        clearPlaintextMemos()
        ThumbnailService.clearAll()
        LinkPreviewCache.shared.clear()
        BarcodeDetector.clearCache()
    }
}
