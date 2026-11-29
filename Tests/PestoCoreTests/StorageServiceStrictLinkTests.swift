// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Strict links are screened before they reach history")
@MainActor
struct StorageServiceStrictLinkTests {
    private let flagged = "https://example.org/nsfw"
    private let ordinary = "https://example.org/health/sexual-health"

    private func capture(_ text: String) -> PasteboardCapture {
        let payload = Data(text.utf8)
        return PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: payload, payloadString: text,
            contentHash: payload.sha256Hex
        )
    }

    @Test("Strict admits ordinary and unknown URLs and refuses a flagged URL before saving")
    func whenStrictCapturesLinks_thenOnlyLocallyFlaggedLinksAreRefused() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.skipExplicitLinks = { true }
        })
        try await service.ingest(capture(ordinary))
        await #expect(throws: MediaAdmissionError.explicitLink) {
            try await service.ingest(capture(flagged))
        }
        let context = ModelContext(container)
        let items = try context.fetch(FetchDescriptor<ClipboardItem>())
        #expect(items.map(\.displayPreviewText) == [ordinary])
        let clip = try #require(items.first)
        await #expect(throws: MediaAdmissionError.explicitLink) {
            try await service.updateText(id: clip.id, text: flagged)
        }
        #expect(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first?
            .displayPreviewText == ordinary)
    }

    @Test("A flagged inbound link is ignored and later records continue")
    func whenSyncReceivesFlaggedLink_thenNoClipOrDeletionIsRecorded() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.skipExplicitLinks = { true }
        })
        let records = try [flagged, ordinary].enumerated().map { index, text in
            let capture = capture(text)
            let meta = SyncItemRecord(
                id: UUID(), plainHash: capture.contentHash, mimeType: capture.typeIdentifier, timestamp: .now
            )
            return try SyncRecord(
                kind: .item, sequence: UInt64(index + 1),
                stamp: SyncStamp(wallMillis: UInt64(index + 1), counter: 0, deviceID: "peer"),
                metadata: SyncRecord.encode(meta), payload: capture.payload
            )
        }
        let summary = try await service.applySync(records)
        let context = ModelContext(container)
        #expect(summary.added == 1)
        #expect(summary.ignored == 1)
        #expect(try context.fetchCount(FetchDescriptor<DeletedItemTombstone>()) == 0)
        #expect(try context.fetch(FetchDescriptor<ClipboardItem>()).map(\.displayPreviewText) == [ordinary])
    }
}
