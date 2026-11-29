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
}
