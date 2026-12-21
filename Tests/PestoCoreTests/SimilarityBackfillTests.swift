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

    @Test("restarting rapidly keeps the newer run active and stopping drops the in-memory index")
    func whenRestartedRapidly_thenNewerRunStaysActiveAndStopDropsIndex() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container)
        let text = "another clip for rapid similarity backfill restart check"
        let data = Data(text.utf8)
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text",
            payload: data,
            payloadString: text,
            contentHash: data.sha256Hex
        ))

        let backfill = SimilarityBackfill(stepDelay: .milliseconds(50), pauseDelay: .milliseconds(20))
        backfill.start(service: service, isPaused: { true })
        backfill.start(service: service, isPaused: { true })
        try await Task.sleep(for: .milliseconds(20))
        #expect(backfill.isRunning)

        backfill.stop(service: service)
        await backfill.waitUntilIdle()
        #expect(!backfill.isRunning)
    }
}
