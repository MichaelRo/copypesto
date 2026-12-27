// SPDX-License-Identifier: MIT
import Foundation

/// Purges every storage- and capture-level in-memory cache that can hold decrypted or decoded clip data.
/// Called by `LockCachePurge` so `Security` depends only on `Storage` and not directly on `Pasteboard`.
@MainActor
enum StorageCachePurge {
    static func clearAll() {
        PreviewTextCache.shared.clear()
        ThumbnailService.clearAll()
        LinkPreviewCache.shared.clear()
        BarcodeDetector.clearCache()
        CardSpecimen.clearCache()
    }
}
