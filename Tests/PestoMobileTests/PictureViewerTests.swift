// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore
@testable import PestoMobile

@Suite("The full-screen picture")
@MainActor
struct PictureViewerTests {
    @Test("a loaded picture is dropped once its clip changes or is hidden")
    func whenTheClipChanges_thenTheOldPictureIsNotShown() {
        func picture(hash: String) -> ClipboardItem {
            ClipboardItem(
                type: .image, previewText: "Image", contentHash: hash, byteSize: 5,
                deviceID: "test-device", sequenceNumber: 1
            )
        }
        let item = picture(hash: "1")
        let key = ClipPreviewView.LoadKey(item: item, allowed: true)
        let loaded = ClipPreviewView.Loaded(key: key, picture: nil)
        #expect(loaded.matching(key) != nil)
        #expect(loaded.matching(ClipPreviewView.LoadKey(item: item, allowed: false)) == nil)

        item.contentHash = "2"
        #expect(loaded.matching(ClipPreviewView.LoadKey(item: item, allowed: true)) == nil)
    }
}
