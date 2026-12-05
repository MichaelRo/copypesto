// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import PestoCore
import SwiftData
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

    @Test("prewarmed hidden shelf ignores ingests even while pinned window is open, then catches up on show")
    func whenPrewarmedAndHidden_thenIngestsDoNotChurnAndShowCatchesUp() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container)
        let first = Data("first clip".utf8)
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: first, payloadString: "first clip",
            timestamp: Date(timeIntervalSince1970: 1000),
            contentHash: SHA256.hash(data: first).map { String(format: "%02x", $0) }.joined()
        ))

        let store = HistoryStore(container: container)
        store.prefetch()
        let appState = AppState()
        appState.historyContainer = container
        appState.historyStore = store

        let controller = OverlayWindowController(appState: appState)
        controller.prewarmLayout()
        defer { controller.hide(immediately: true) }

        appState.isPinnedWindowVisible = true
        let second = Data("second clip".utf8)
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: second, payloadString: "second clip",
            timestamp: Date(timeIntervalSince1970: 2000),
            contentHash: SHA256.hash(data: second).map { String(format: "%02x", $0) }.joined()
        ))
        try await store.waitForRefresh()

        appState.isPinnedWindowVisible = false
        let third = Data("third clip".utf8)
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: third, payloadString: "third clip",
            timestamp: Date(timeIntervalSince1970: 3000),
            contentHash: SHA256.hash(data: third).map { String(format: "%02x", $0) }.joined()
        ))
        try await store.waitForRefresh()
        #expect(store.items.count == 2)

        store.catchUpIfNeeded()
        appState.shelfCatchUpGeneration &+= 1
        controller.show()
        appState.isOverlayVisible = true

        #expect(store.items.first?.displayPreviewText == "third clip")
        #expect(store.items.count == 3)
    }
}
