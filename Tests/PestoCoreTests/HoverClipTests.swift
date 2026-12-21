// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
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

    private struct FailingDecodeBackend: MediaDecodeBackend {
        func thumbnailPNG(from _: Data, maxPixel _: Int) async -> Data? {
            nil
        }

        func thumbnailJPEG(from _: Data, maxPixel _: Int, maxBytes _: Int) async -> Data? {
            nil
        }

        func snapshotThumbnail(
            from _: Data,
            maxPixel _: Int,
            maxBytes _: Int,
            keepsTransparency _: Bool
        ) async
        -> Data? {
            nil
        }

        func animatedGIF(from _: Data, maxPixel _: Int, maxFrames _: Int) async -> Data? {
            nil
        }

        func svgThumbnailPNG(from _: Data, maxPixel _: Int) async -> Data? {
            nil
        }

        func pixelDimensions(of _: Data) async -> (width: Int, height: Int)? {
            nil
        }

        func opensAsPDF(_: Data, maxBytes _: Int) async -> Bool {
            false
        }

        func boundedPNG(from _: Data, maxPixel _: Int) async -> Data? {
            nil
        }

        func pictureSignals(from _: Data) async -> PictureSignals? {
            nil
        }

        func screeningFrames(from _: Data, maxPixel _: Int, maxFrames _: Int) async -> [Data]? {
            nil
        }

        func ingestProbe(from _: Data, readingSignals _: Bool) async -> MediaIngestProbe? {
            nil
        }
    }

    @Test("hover clip routes image and SVG media through MediaDecoding instead of returning raw untrusted bytes")
    func whenMediaDecodeBackendFails_thenHoverClipReturnsNoMediaInsteadOfRawBytes() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())
        let png = try #require(ImageDownsampler.thumbnailPNG(from: SeedFixtures.animatedGIFData(side: 8), maxPixel: 8))
        let imageID = UUID()
        try await service.ingest(
            PasteboardCapture(
                typeIdentifier: "public.png", payload: png, timestamp: .now, contentHash: png.sha256Hex
            ),
            preferredItemID: imageID
        )
        let svgText = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"></svg>"
        let svgData = Data(svgText.utf8)
        let svgID = UUID()
        try await service.ingest(
            PasteboardCapture(
                typeIdentifier: "public.utf8-plain-text", payload: svgData, payloadString: svgText,
                timestamp: .now, contentHash: svgData.sha256Hex
            ),
            preferredItemID: svgID
        )
        await service.waitForBackgroundWork()

        try await MediaDecoding.$taskOverride.withValue(FailingDecodeBackend()) {
            let imageDetail = try #require(try await service.hoverClip(id: imageID))
            #expect(imageDetail.media == nil)

            let svgDetail = try #require(try await service.hoverClip(id: svgID))
            #expect(svgDetail.media == nil)
        }
    }

    @Test("hoverRecognizedText refuses secret or pending clips")
    func whenClipIsSecretOrPending_thenHoverRecognizedTextReturnsNil() async throws {
        struct FixedRecognizer: TextRecognizing {
            let text: String
            func recognize(imageData _: Data) async -> String? {
                text
            }
        }

        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.textRecognizer = FixedRecognizer(text: "Confidential receipt 1234")
        })
        let png = try #require(ImageDownsampler.thumbnailPNG(from: SeedFixtures.animatedGIFData(side: 8), maxPixel: 8))
        let secretID = UUID()
        try await service.ingest(
            PasteboardCapture(
                typeIdentifier: "public.png", payload: png, timestamp: .now, contentHash: png.sha256Hex
            ),
            preferredItemID: secretID
        )
        await service.waitForBackgroundWork()

        let unlockedOCR = try await service.hoverRecognizedText(id: secretID, collectionLock: .none, scope: nil)
        #expect(unlockedOCR == "Confidential receipt 1234")

        let context = ModelContext(container)
        var desc = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == secretID })
        desc.fetchLimit = 1
        let item = try #require(try context.fetch(desc).first)
        item.sensitivityRaw = SensitivityCategory.apiKey.rawValue
        try context.saveOrRollback()

        let secretOCR = try await service.hoverRecognizedText(id: secretID, collectionLock: .none, scope: nil)
        #expect(secretOCR == nil)

        item.sensitivityRaw = nil
        item.analysisPending = true
        try context.saveOrRollback()

        let pendingOCR = try await service.hoverRecognizedText(id: secretID, collectionLock: .none, scope: nil)
        #expect(pendingOCR == nil)
    }
}
