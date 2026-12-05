// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Split to Stack")
struct StackSplitTests {
    @Test("lines are split on any line ending, and blank lines are dropped")
    func whenLines_thenSplit() {
        #expect(StackSplit.parts(of: "one\r\ntwo\n\n  \nthree\rfour", by: .lines) == ["one", "two", "three", "four"])
        #expect(StackSplit.parts(of: "  indented stays  \nx", by: .lines) == ["  indented stays  ", "x"])
    }

    @Test("tab-separated cells are read row by row, and empty cells are dropped")
    func whenCells_thenRowMajor() {
        let range = "Ada\tLovelace\tada@example.com\nAlan\t\tturing@example.com\n"
        #expect(StackSplit.parts(of: range, by: .cells) == [
            "Ada", "Lovelace", "ada@example.com", "Alan", "turing@example.com"
        ])
    }

    @Test("a split is offered only when it gives two parts or more")
    func whenOffered_thenOnlyUsefulSplits() {
        #expect(StackSplit.offered(for: "just one line").isEmpty)
        #expect(StackSplit.offered(for: "one\n\n").isEmpty)
        #expect(StackSplit.offered(for: "a\nb") == [.lines])
        #expect(StackSplit.offered(for: "a\tb") == [.cells])
        #expect(StackSplit.offered(for: "a\tb\nc\td") == [.lines, .cells])
        #expect(StackSplit.offered(for: "a\tb\nc") == [.lines, .cells])
        #expect(StackSplit.offered(for: "a\t\nb\t") == [.lines])
    }

    @Test("parts become plain-text stack items with their own text")
    func whenStacked_thenTextItems() {
        let items = PasteStack.Item.parts(of: "one\ntwo", by: .lines, isProtected: false).items
        #expect(items.map(\.previewText) == ["one", "two"])
        #expect(items.allSatisfy { !$0.isProtected && $0.richPayload == nil && $0.pasteboardData == nil })
        if case let .text(text) = items[1].payloadKind { #expect(text == "two") } else { Issue.record("not text") }
    }

    @Test("a secret's parts stay protected and never show their text")
    func whenSecretSplit_thenProtectedAndMasked() {
        let items = PasteStack.Item.parts(of: "hunter2\ns3cret", by: .lines, isProtected: true).items
        #expect(items.count == 2)
        let allProtected = items.allSatisfy(\.isProtected)
        #expect(allProtected)
        #expect(items.allSatisfy { !$0.previewText.contains("hunter2") && !$0.previewText.contains("s3cret") })
        if case let .text(text) = items[0].payloadKind { #expect(text == "hunter2") } else { Issue.record("not text") }
    }

    @Test("a split keeps at most the stack's limit")
    func whenManyLines_thenCut() {
        let text = (1...150).map(String.init).joined(separator: "\n")
        let limited = PasteStack.Item.parts(of: text, by: .lines, isProtected: true)
        #expect(limited.items.count == PasteStack.maxItems)
        #expect(limited.leftOut == 50)
    }

    @Test("a stacked secret clip shows its mask in the stack panel, never its text")
    func whenSecretClipStacked_thenPreviewIsMasked() throws {
        let item = ClipboardItem(
            type: .text, previewText: "sk-live-abc123", contentHash: UUID().uuidString, byteSize: 14,
            deviceID: "test", sequenceNumber: 1
        )
        item.sensitivityRaw = SensitivityCategory.apiKey.rawValue
        let stacked = try #require(PasteStack.Item(clip: item))
        #expect(stacked.isProtected)
        #expect(!stacked.previewText.contains("sk-live"))
        #expect(stacked.previewText == item.localizedMaskedPreview)
        if case let .text(text) = stacked.payloadKind { #expect(text == "sk-live-abc123") } else {
            Issue.record("not text")
        }
    }

    private func clip(_ text: String, type: ClipboardType = .text, blobOpens: Bool = true) throws -> ClipboardItem {
        let item = ClipboardItem(
            type: type, previewText: text, contentHash: UUID().uuidString, byteSize: text.utf8.count,
            deviceID: "test", sequenceNumber: 1
        )
        let sealed = try BlobEncryption().encrypt(
            Data(text.utf8), associatedData: BlobEncryption.associatedData(itemID: item.id, field: .blob)
        )
        let blob = ClipboardBlob(
            encryptedData: blobOpens ? sealed.ciphertext : Data([1, 2, 3]), nonceData: sealed.nonce,
            mimeType: "public.utf8-plain-text"
        )
        blob.aadBound = true
        item.blob = blob
        return item
    }

    @Test("a text or code clip offers its splits; a picture, a filtered, a pending or a huge clip offers none")
    func whenClipKinds_thenOnlyTextOffers() throws {
        #expect(try StackSplit.offered(for: clip("a\nb")) == [.lines])
        #expect(try StackSplit.offered(for: clip("a\tb", type: .code)) == [.cells])
        #expect(try StackSplit.offered(for: clip("a\nb", type: .image)).isEmpty)
        let pending = try clip("a\nb")
        pending.analysisPending = true
        #expect(StackSplit.offered(for: pending).isEmpty)
        let huge = try clip("a\nb")
        huge.byteSize = StackSplit.maxClipBytes + 1
        #expect(StackSplit.offered(for: huge).isEmpty)
    }

    @Test("the whole decrypted text is split, never the preview in its place")
    func whenWholeText_thenBlobOrNothing() throws {
        let item = try clip("one\ntwo")
        item.previewText = "one"
        #expect(StackSplit.wholeText(of: item) == "one\ntwo")
        #expect(try StackSplit.wholeText(of: clip("one\ntwo", blobOpens: false)) == nil)
    }

    @Test("what a stack writes for an item with no stored bytes is its text, never the panel's mask")
    func whenNoBytes_thenTheTextIsWrittenNotTheMask() {
        let split = PasteStack.Item.parts(of: "hunter2\ns3cret", by: .lines, isProtected: true).items
        #expect(split.map(\.textToWrite) == ["hunter2", "s3cret"])
        let bare = ClipboardItem(
            type: .text, previewText: "sk-live-abc123", contentHash: UUID().uuidString, byteSize: 14,
            deviceID: "test", sequenceNumber: 1
        )
        bare.sensitivityRaw = SensitivityCategory.apiKey.rawValue
        #expect(PasteStack.Item(clip: bare)?.textToWrite == "sk-live-abc123")
        let picture = PasteStack.Item(previewText: "Image", payloadKind: .nonText)
        #expect(picture.textToWrite == "Image")
    }
}
