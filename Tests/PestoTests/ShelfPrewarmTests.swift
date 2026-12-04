// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import Testing
@testable import Pesto

@Suite("The launch prewarm decodes only pictures a card would draw")
@MainActor
struct ShelfPrewarmTests {
    private func picture(secret: Bool = false, pending: Bool = false) -> ClipboardItem {
        let item = ClipboardItem(
            type: .image, sourceAppName: "Preview", previewText: "", contentHash: UUID().uuidString,
            byteSize: 10, deviceID: "test-device", sequenceNumber: 1
        )
        if secret { item.sensitivityRaw = "creditCard" }
        item.analysisPending = pending
        return item
    }

    @Test("an ordinary picture is prewarmed")
    func whenPictureIsJudgedAndClear_thenItIsPrewarmed() {
        #expect(ShelfPrewarm.prewarmsPicture(picture()))
    }

    @Test("a picture holding a secret, or still waiting for its scan, is decoded only when shown (ADR 0091)")
    func whenPictureIsSecretOrPending_thenItIsNotPrewarmed() {
        #expect(!ShelfPrewarm.prewarmsPicture(picture(secret: true)))
        #expect(!ShelfPrewarm.prewarmsPicture(picture(pending: true)))
    }
}
