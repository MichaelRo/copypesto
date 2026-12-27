// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

extension CoreGlobals {
    @Suite("LockCachePurge clears shared caches", .serialized)
    @MainActor
    struct LockCachePurgeTests {
        @Test("clearAll purges decrypted previews, thumbnails, link previews, barcodes and authentication grace")
        func whenClearAllRuns_thenSharedCachesAndGraceAreCleared() async throws {
            try await BarcodeDetector.$taskScope.withValue(.init()) {
                defer { AuthenticationGrace.shared.clear() }
                let id = UUID()
                let nonce = Data([1, 2, 3, 4])
                var decryptedCount = 0
                _ = PreviewTextCache.shared.text(id: id, nonce: nonce) {
                    decryptedCount += 1
                    return "secret preview"
                }
                let image = try #require(PlatformImage(data: Data([
                    0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x01, 0x00, 0x01, 0x00,
                    0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0x21,
                    0xF9, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x2C, 0x00, 0x00,
                    0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x02, 0x02, 0x44,
                    0x01, 0x00, 0x3B
                ])))
                ThumbnailCache.shared.store(.init(image: image, isAnimated: false, byteSize: 42), for: id)
                let url = try #require(URL(string: "https://lock-purge-test.invalid/\(id.uuidString)"))
                LinkPreviewCache.shared.store(
                    .init(title: "Private", siteName: nil, faviconData: nil, ogImageData: nil),
                    for: url
                )
                _ = await BarcodeDetector.detect(id: id, contentHash: "h", imageData: { Data("not-an-image".utf8) })
                #expect(BarcodeDetector.cached(id: id, contentHash: "h") != nil)
                AuthenticationGrace.shared.record()

                LockCachePurge.clearAll()

                _ = PreviewTextCache.shared.text(id: id, nonce: nonce) {
                    decryptedCount += 1
                    return "secret preview"
                }
                #expect(decryptedCount == 2, "preview cache entry was purged")
                #expect(ThumbnailCache.shared.entry(for: id, byteSize: 42) == nil)
                #expect(LinkPreviewCache.shared.entry(for: url) == nil)
                #expect(BarcodeDetector.cached(id: id, contentHash: "h") == nil)
                #expect(!AuthenticationGrace.shared.isActive(window: 60))
            }
        }

        @Test("clearAll(clearGrace: false) purges caches while leaving shared authentication grace intact")
        func whenClearGraceIsFalse_thenGraceStaysActive() throws {
            defer { AuthenticationGrace.shared.clear() }
            let url = try #require(URL(string: "https://lock-purge-test.invalid/\(UUID().uuidString)"))
            LinkPreviewCache.shared.store(
                .init(title: "Private", siteName: nil, faviconData: nil, ogImageData: nil),
                for: url
            )
            AuthenticationGrace.shared.record()

            LockCachePurge.clearAll(clearGrace: false)

            #expect(LinkPreviewCache.shared.entry(for: url) == nil)
            #expect(AuthenticationGrace.shared.isActive(window: 60))
        }
    }
}
