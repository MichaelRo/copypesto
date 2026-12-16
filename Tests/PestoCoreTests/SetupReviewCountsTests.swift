// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("The review's live counts come from the store, and say only how many", .serialized)
struct SetupReviewCountsTests {
    private let container: ModelContainer
    private let service: StorageService
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    init() async throws {
        container = try ModelContainerSetup.makeInMemory()
        service = StorageService(modelContainer: container)
    }

    private func ingest(_ text: String, type: String, daysAgo: Double) async throws {
        try await service.ingest(PasteboardCapture(
            typeIdentifier: type, payload: Data(text.utf8), payloadString: text,
            timestamp: now.addingTimeInterval(-daysAgo * 86_400),
            contentHash: SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        ))
    }

    @Test("links used in the past two weeks are counted with the number of different days")
    func whenLinksCopied_thenCountAndDays() async throws {
        try await ingest("https://a.example/1", type: "public.url", daysAgo: 0)
        try await ingest("https://a.example/2", type: "public.url", daysAgo: 0.2)
        try await ingest("https://a.example/3", type: "public.url", daysAgo: 3)
        try await ingest("https://a.example/4", type: "public.url", daysAgo: 20)
        try await ingest("plain words", type: "public.utf8-plain-text", daysAgo: 1)

        let counts = try await service.setupReviewCounts(now: now, calendar: Calendar(identifier: .gregorian))
        #expect(counts.linksCopied.total == 3)
        #expect(counts.linksCopied.days == 2)
    }

    @Test("pinned clips, snippets among them, are counted")
    func whenPinned_thenCounted() async throws {
        try await ingest("one", type: "public.utf8-plain-text", daysAgo: 1)
        try await ingest("two {{name}}", type: "public.utf8-plain-text", daysAgo: 1)
        let context = ModelContext(container)
        for item in try context.fetch(FetchDescriptor<ClipboardItem>()) {
            item.isPinned = true
        }
        try context.save()

        let counts = try await service.setupReviewCounts(now: now, calendar: .current)
        #expect(counts.pinned == 2)
    }
}
