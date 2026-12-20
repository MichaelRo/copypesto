// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Hover details are independent of the stored clip's lifetime")
struct HoverClipTests {
    @Test("the open detail survives a local removal as a value, and the next read finds no clip")
    func whenClipIsDeleted_thenTheOpenDetailRemainsSafeAndReloadFindsNothing() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())
        let id = UUID()
        let text = String(repeating: "Bring the basil from the balcony. ", count: 30)
        try await service.ingest(
            PasteboardCapture(
                typeIdentifier: "public.utf8-plain-text", payload: Data(text.utf8), payloadString: text,
                timestamp: .now, contentHash: Data(text.utf8).sha256Hex
            ),
            preferredItemID: id
        )
        let detail = try #require(try await service.hoverClip(id: id))
        #expect(detail.text == text)

        #expect(try await service.deleteItem(id: id))

        #expect(detail.text == text)
        #expect(try await service.hoverClip(id: id) == nil)
    }

    @Test("hover clip carries full recognized text (> 500 chars) and template/mime flags")
    func whenPictureHasLongRecognizedText_thenHoverClipCarriesFullText() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("hover-ocr-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let ocrStore = RecognizedTextStore(directory: tempDir)
        let longReceipt = (1...30).map { "ITEM \($0)    $\($0).00" }.joined(separator: "\n")
        #expect(longReceipt.count > CardPreviewText.previewLength)

        struct FixedRecognizer: TextRecognizing {
            let text: String
            func recognize(imageData _: Data) async -> String? {
                text
            }
        }

        let service = StorageService(modelContainer: container, environment: .testing {
            $0.textRecognizer = FixedRecognizer(text: longReceipt)
            $0.recognizedTexts = ocrStore
        })
        let gif = SeedFixtures.animatedGIFData(side: 16)
        let id = UUID()
        try await service.ingest(
            PasteboardCapture(
                typeIdentifier: "com.compuserve.gif", payload: gif, timestamp: .now, contentHash: gif.sha256Hex
            ),
            preferredItemID: id
        )
        await service.waitForBackgroundWork()

        let detail = try #require(try await service.hoverClip(id: id))
        #expect(detail.recognizedText == longReceipt)
        #expect(detail.mimeType == "com.compuserve.gif")
        #expect(detail.canCopyRecognizedText)
    }
}
