// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("Copy Result keeps a protected answer protected", .serialized)
    @MainActor
    final class AIResultCopyTests {
        private let state = AppState()

        init() {
            AppPasteboard.general.clearContents()
        }

        private var boardTypes: [String] {
            (AppPasteboard.general.types ?? []).map(\.rawValue)
        }

        @Test("an answer made from a shown secret is copied concealed")
        func whenAnswerIsProtected_thenCopyIsMarkedConcealed() {
            let result = AIResult(action: .summarize, sourcePreview: "s", result: "4242 4242", isProtected: true)

            state.copyAIResult(result)

            #expect(AppPasteboard.general.string(forType: .string) == "4242 4242")
            #expect(PasteboardProtection.isProtected(types: boardTypes))
        }

        @Test("an ordinary answer is copied without the marker")
        func whenAnswerIsOrdinary_thenCopyIsUnmarked() {
            state.copyAIResult(AIResult(action: .summarize, sourcePreview: "s", result: "lunch at noon"))

            #expect(AppPasteboard.general.string(forType: .string) == "lunch at noon")
            #expect(!PasteboardProtection.isProtected(types: boardTypes))
        }

        @Test("an ordinary answer is ingested into storage and visible in HistoryStore")
        func whenAnswerIsOrdinary_thenCopyIngestsIntoHistory() async throws {
            let container = try ModelContainerSetup.makeInMemory()
            let service = StorageService(modelContainer: container, environment: .testing())
            let store = HistoryStore(container: container)
            state.storageService = service
            state.historyStore = store

            state.copyAIResult(AIResult(action: .summarize, sourcePreview: "s", result: "Summary: lunch at noon"))
            let deadline = ContinuousClock.now + .seconds(10)
            while store.items.isEmpty, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(25))
            }

            #expect(store.items.map(\.displayPreviewText) == ["Summary: lunch at noon"])
        }
    }
}
