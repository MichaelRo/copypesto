// SPDX-License-Identifier: MIT
import Foundation

/// Purges every storage- and capture-level in-memory cache that can hold decrypted or decoded clip data.
/// Called by `LockCachePurge` so `Security` depends only on `Storage` and not directly on `Pasteboard`.
enum StorageCachePurge {
    /// Selective eviction for single-clip or small-batch deletes/restores so a 1-clip mutation does not force
    /// re-decryption of 1,000+ unrelated clips. History Lock, Clear History, and Clear Everything still call
    /// `clearPlaintextMemos()`.
    static func evictPlaintextMemos(for ids: [UUID]) {
        guard !ids.isEmpty else { return }
        if ids.count > 32 {
            clearPlaintextMemos()
            return
        }
        PreviewTextCache.shared.remove(ids: ids)
        CardSpecimen.clearCache()
    }

    /// Nonisolated purge of every plaintext string/specimen memo — called on History Lock, Clear History,
    /// Clear Everything, Treat as Secret, text edits, undo/redo, and sync mutations.
    static func clearPlaintextMemos() {
        PreviewTextCache.shared.clear()
        CardSpecimen.clearCache()
        Pinboard.clearCompiledRuleCache()
    }

    @MainActor
    static func clearAll() {
        clearPlaintextMemos()
        ThumbnailService.clearAll()
        LinkPreviewCache.shared.clear()
        BarcodeDetector.clearCache()
    }
}
