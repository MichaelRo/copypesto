// SPDX-License-Identifier: MIT
import Foundation

/// Single entry point for purging every shared in-memory cache that can hold decrypted or decoded clip data when
/// History Lock engages or unreadable history is discarded after key loss (ADR 0002, ADR 0003).
@MainActor
public enum LockCachePurge {
    /// Clears decrypted preview text, thumbnails, link previews, barcode results, and (optionally) authentication
    /// grace. Pass `clearGrace: false` when the caller manages its own `AuthenticationGrace` instance (for example
    /// `MobileHistoryLock`).
    public static func clearAll(clearGrace: Bool = true) {
        PreviewTextCache.shared.clear()
        ThumbnailService.clearAll()
        LinkPreviewCache.shared.clear()
        BarcodeDetector.clearCache()
        if clearGrace { AuthenticationGrace.shared.clear() }
    }
}
