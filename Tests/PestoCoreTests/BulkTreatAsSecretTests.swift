// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Treat as Secret on a selection: every unmasked text at once, as one Undo step (December 3, note 3)")
@MainActor
struct BulkTreatAsSecretTests {
    private func capture(_ text: String) -> PasteboardCapture {
        let payload = Data(text.utf8)
        return PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: payload, payloadString: text,
            contentHash: payload.sha256Hex
        )
    }

    private func make() throws -> (StorageService, ModelContainer) {
        let container = try ModelContainerSetup.makeInMemory()
        let rules = LearnedRuleStore(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("bulk-secret-\(UUID().uuidString)").appendingPathComponent("rules.sealed"),
            isEnabled: { true }
        )
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.nsfwMode = { .blur }
            $0.learnedRules = rules
        })
        return (service, container)
    }

    private func copied(_ texts: [String], into service: StorageService, _ container: ModelContainer) async throws
        -> [ClipboardItem]
    {
        for text in texts {
            try await service.ingest(capture(text))
        }
        await service.waitForBackgroundWork()
        return try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
    }

    private func fresh(_ id: UUID, _ container: ModelContainer) throws -> ClipboardItem {
        try #require(ModelContext(container).fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.id == id }
        )).first)
    }

    @Test("every selected text is masked and taught, and one Undo shows them all again and forgets every rule")
    func whenSeveralTextsAreTreatedAsSecret_thenOneUndoRestoresThemAll() async throws {
        let (service, container) = try make()
        let clips = try await copied(
            ["the vault code is under the mat", "door code 4471 at the back"],
            into: service,
            container
        )

        #expect(try await service.treatAsSecret(ids: clips.map(\.id)) == 2)

        for clip in clips {
            #expect(try fresh(clip.id, container).sensitivity == .markedSecret)
            #expect(service.learnedRules.all().contains(.secretValue, clip.contentHash))
        }
        #expect(service.undoHistory.recordedCount == 1)

        let undone = try await service.undo()
        #expect(undone?.label == .treatAsSecret(2))
        for clip in clips {
            #expect(try fresh(clip.id, container).sensitivityRaw == nil)
        }
        #expect(service.learnedRules.all().isEmpty)
    }

    @Test("a clip already hidden, or not a text, is left as it is and not counted")
    func whenTheSelectionHoldsAHiddenClip_thenOnlyTheUnmaskedTextChanges() async throws {
        let (service, container) = try make()
        let clips = try await copied(
            ["the vault code is under the mat", "door code 4471 at the back"],
            into: service,
            container
        )
        try await service.treatAsSecret(id: clips[0].id)

        #expect(try await service.treatAsSecret(ids: clips.map(\.id) + [UUID()]) == 1)
        #expect(try fresh(clips[1].id, container).sensitivity == .markedSecret)
        #expect(service.undoHistory.recordedCount == 2)
        #expect(try await service.treatAsSecret(ids: clips.map(\.id)) == 0)
        #expect(service.undoHistory.recordedCount == 2, "nothing changed, so nothing to undo")
    }

    @Test("a selection offers Treat as Secret for unmasked texts, code, and pictures only")
    func whenASelectionIsPlanned_thenOnlyEligibleClipsAreTargets() {
        let text = UUID(), secret = UUID(), picture = UUID(), link = UUID(), pending = UUID()
        let targets = ShelfBulk.treatAsSecretTargets([
            .init(id: text, type: .text, sensitivityRaw: nil, analysisPending: false),
            .init(id: secret, type: .text, sensitivityRaw: "markedSecret", analysisPending: false),
            .init(id: picture, type: .image, sensitivityRaw: nil, analysisPending: false),
            .init(id: link, type: .url, sensitivityRaw: nil, analysisPending: false),
            .init(id: pending, type: .code, sensitivityRaw: nil, analysisPending: true)
        ])
        #expect(targets == [text, picture])
    }
}
