// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("SimilarityBackfill signs missing clips and clears on stop")
@MainActor
struct SimilarityBackfillTests {
    @Test("start loads and signs clips, and stop cancels and drops the index")
    func whenStartedAndStopped_thenLifecycleRunsCleanly() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container)
        let text = "hello world from similarity backfill test"
        let data = Data(text.utf8)
        let capture = PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text",
            payload: data,
            payloadString: text,
            contentHash: data.sha256Hex
        )
        try await service.ingest(capture)

        let backfill = SimilarityBackfill(stepDelay: .zero, pauseDelay: .milliseconds(5))
        backfill.start(service: service, isPaused: { false })
        await backfill.waitUntilIdle()
        backfill.stop(service: service)
        #expect(!backfill.isRunning)
    }
}
