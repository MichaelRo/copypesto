// SPDX-License-Identifier: MIT
import Testing

/// Parent suite for Core tests that touch process-wide caches (`BarcodeDetector`, `AuthenticationGrace.shared`,
/// `PreviewTextCache.shared`, `ThumbnailCache.shared`, `LinkPreviewCache.shared`), so local parallel `swift test`
/// runs never race on shared singletons.
@Suite(.serialized)
enum CoreGlobals {}
