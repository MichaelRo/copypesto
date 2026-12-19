// SPDX-License-Identifier: MIT
import Foundation

/// Clears every shared in-memory cache that holds decrypted previews, thumbnails, link metadata, or decoded barcodes.
/// Lives in `Storage` so `Security` purges all data caches through the existing `Security->Storage` edge without
/// introducing a direct `Security->Pasteboard` dependency.
@MainActor
public enum DecodedCaches {
    public static func clearAll() {
        PreviewTextCache.shared.clear()
        ThumbnailService.clearAll()
        LinkPreviewCache.shared.clear()
        BarcodeDetector.clearCache()
    }
}
