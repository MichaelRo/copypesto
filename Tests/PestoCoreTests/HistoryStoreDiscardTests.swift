// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("The shared history follows a history that is discarded and restored", .serialized)
@MainActor
struct HistoryStoreDiscardTests {
    private let container: ModelContainer
    private let service: StorageService

    init() async throws {
        container = try ModelContainerSetup.makeInMemory()
        service = StorageService(modelContainer: container)
    }

    private func ingest(_ text: String, at seconds: Double) async throws {
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: Data(text.utf8), payloadString: text,
            timestamp: Date(timeIntervalSince1970: seconds),
            contentHash: SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        ))
    }

    @Test("a history discarded in one sweep and restored with the same ids lists each clip once")
    func whenDiscardedAndRestoredWithTheSameIDs_thenNoDuplicates() async throws {
        try await ingest("first", at: 1000)
        try await ingest("second", at: 2000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        store.refresh()
        _ = store.searchIndex()
        let ids = store.items.map(\.id)
        #expect(ids.count == 2)

        try UnreadableHistory.discard(in: ModelContext(container))
        try await store.waitForRefresh()
        let context = ModelContext(container)
        for (offset, id) in ids.enumerated() {
            context.insert(ClipboardItem(
                id: id, type: .text, previewText: "back \(offset)", contentHash: "back-\(offset)", byteSize: 6,
                deviceID: "test", sequenceNumber: Int64(offset + 10)
            ))
        }
        try context.save()
        try await store.waitForRefresh()

        #expect(store.items.count == 2)
        #expect(Set(store.items.map(\.id)) == Set(ids))
        #expect(store.searchIndex()?.ids().count == 2)
        #expect(store.items.allSatisfy { !$0.isDeleted && $0.modelContext != nil })
    }

    @Test("a history discarded while the shelf is hidden is gone once the store lets go of it")
    func whenDiscardedWhileHiddenAndTrimmed_thenNothingIsListed() async throws {
        try await ingest("sealed under a lost key", at: 1000)
        let store = HistoryStore(container: container)
        store.prefetch()
        #expect(store.items.count == 1)

        try UnreadableHistory.discard(in: ModelContext(container))
        store.trim()
        store.setVisible(true)
        try await store.waitForRefresh()

        #expect(store.items.isEmpty)
    }
}
