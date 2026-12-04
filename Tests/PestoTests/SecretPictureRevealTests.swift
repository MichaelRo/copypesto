// SPDX-License-Identifier: MIT
import AppKit
import CryptoKit
import Foundation
import PestoCore
import SwiftData
import Testing
@testable import Pesto

private struct FixedText: TextRecognizing {
    let text: String

    func recognize(imageData _: Data) async -> String? {
        text
    }
}

extension HostedGlobals {
    @Suite("Show on a hidden clip that is a picture (ADR 0091)", .serialized)
    @MainActor
    struct SecretPictureRevealTests {
        private let container: ModelContainer
        private let service: StorageService

        init() throws {
            container = try ModelContainerSetup.makeInMemory()
            service = StorageService(modelContainer: container, environment: .testing {
                $0.nsfwMode = { .show }
                $0.textRecognizer = FixedText(text: "VISA\n4242\n4242\n4242\n4242")
            })
        }

        private func secretPicture() async throws -> ClipboardItem {
            let rep = try #require(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
            ))
            let png = try #require(rep.representation(using: .png, properties: [:]))
            let hash = SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined()
            try await service.ingest(PasteboardCapture(typeIdentifier: "public.png", payload: png, contentHash: hash))
            await service.waitForBackgroundWork()
            return try #require(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first)
        }

        @Test("a photo of a card is a hidden credit card, and Show after authentication produces its picture")
        func whenSecretPictureIsShown_thenRevealIsPicture() async throws {
            let item = try await secretPicture()
            #expect(item.sensitivityRaw == SensitivityCategory.creditCard.rawValue)
            #expect(item.type == .image)

            let revealed = await CardReveal.reveal(item, authenticate: { _ in true })
            #expect(revealed == .picture)
        }

        @Test("without authentication Show produces nothing")
        func whenAuthenticationIsRefused_thenNothingIsRevealed() async throws {
            let item = try await secretPicture()
            let revealed = await CardReveal.reveal(item, authenticate: { _ in false })
            #expect(revealed == nil)
        }

        @Test("a card for a secret picture draws no thumbnail until it is shown")
        func whenSecretPictureIsCovered_thenNoThumbnailIsDrawn() async throws {
            let item = try await secretPicture()
            ThumbnailCache.shared.store(
                .init(image: NSImage(size: NSSize(width: 4, height: 4)), isAnimated: false, byteSize: item.byteSize),
                for: item.id
            )
            let card = ClipboardCard(item: item)
            #expect(card.shownThumbnail == nil)
            #expect(card.secretPictureStaysCovered)
        }
    }
}
