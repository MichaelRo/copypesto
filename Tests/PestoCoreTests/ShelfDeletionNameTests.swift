// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("What the delete question calls a clip")
struct ShelfDeletionNameTests {
    private func item(_ type: ClipboardType = .text, _ preview: String) -> ClipboardItem {
        ClipboardItem(
            type: type, previewText: preview, contentHash: preview, byteSize: 5, deviceID: "d", sequenceNumber: 1
        )
    }

    @Test("a clip reads as its first line, a titled one as its title, a picture as its kind")
    func whenNamed_thenItReadsAsItsCard() {
        let titled = item(.text, "body")
        titled.customTitle = "Guest Wi-Fi"

        #expect(ShelfDeletion.name(of: item(.text, "\n  Team lunch\nat noon"), isCovered: false) == "“Team lunch”")
        #expect(ShelfDeletion.name(of: titled, isCovered: false) == "“Guest Wi-Fi”")
        #expect(ShelfDeletion.name(of: item(.image, "IBAN DE00"), isCovered: false) == "Image")
    }

    @Test("a covered clip, titled or not, is never named")
    func whenCovered_thenNotNamed() {
        let titled = item(.text, "body")
        titled.customTitle = "Private"

        #expect(ShelfDeletion.name(of: titled, isCovered: true) == "a hidden clip")
        titled.analysisPending = true
        #expect(ShelfDeletion.name(of: titled, isCovered: false) == "a hidden clip")
    }

    @Test("a secret reads as its mask")
    func whenSecret_thenMasked() {
        let secret = item(.text, "4111 1111 1111 1111")
        secret.sensitivityRaw = SensitivityCategory.creditCard.rawValue
        #expect(ShelfDeletion.name(of: secret, isCovered: false) == "a hidden clip")

        secret.sensitivityMaskedPreview = "•••• 1111"
        #expect(ShelfDeletion.name(of: secret, isCovered: false) == "“•••• 1111”")
    }

    @Test("a long line is cut, and a long list says how many more")
    func whenLong_thenShortened() {
        #expect(ShelfDeletion.name(of: item(.text, String(repeating: "a", count: 200)), isCovered: false).count == 62)
        #expect(ShelfDeletion.list(["A", "B"]) == "A, B")
        #expect(ShelfDeletion.list(["A", "B", "C", "D", "E"]) == "A, B, C and 2 more")
    }

    @Test("a clip a search hides is said not to be shown, also when it is the only one")
    func whenTheOnlyClipIsHidden_thenNotShown() {
        let shown = UUID()
        let hidden = UUID()
        let name: (UUID) -> String? = { $0 == shown ? "A" : "B" }

        #expect(ShelfDeletion.named([hidden], shown: [shown], name: name) == .notShown("B"))
        #expect(ShelfDeletion.named([shown], shown: [shown], name: name) == .clip("A"))
        #expect(ShelfDeletion.named([shown, hidden], shown: [shown], name: name) == .notShown("B"))
        #expect(ShelfDeletion.named([shown, UUID()], shown: [], name: name) == .notShown("A, B"))
        #expect(ShelfDeletion.named([shown], shown: [shown]) { _ in nil } == .nothing)
    }
}
