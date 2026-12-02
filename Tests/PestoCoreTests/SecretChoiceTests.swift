// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Treat as Secret, Not a Secret and Mark as Sensitive, with what they teach (ADR 0090)")
@MainActor
struct SecretChoiceTests {
    private let token = "k3v9P2xLqR8nA7Fz1JbWmYsTcUe5Hg6XnMpZjQ4D"

    private func capture(_ text: String) -> PasteboardCapture {
        let payload = Data(text.utf8)
        return PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: payload, payloadString: text,
            contentHash: payload.sha256Hex
        )
    }

    private func make(learns: Bool = true) throws -> (StorageService, ModelContainer) {
        let container = try ModelContainerSetup.makeInMemory()
        let rules = LearnedRuleStore(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("secret-choice-\(UUID().uuidString)").appendingPathComponent("rules.sealed"),
            isEnabled: { learns }
        )
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.nsfwMode = { .blur }
            $0.learnedRules = rules
        })
        return (service, container)
    }

    private func copied(_ text: String, into service: StorageService, _ container: ModelContainer) async throws
        -> ClipboardItem
    {
        try await service.ingest(capture(text))
        await service.waitForBackgroundWork()
        return try #require(ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first)
    }

    private func fresh(_ id: UUID, _ container: ModelContainer) throws -> ClipboardItem {
        try #require(ModelContext(container).fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.id == id }
        )).first)
    }

    // MARK: Treat as Secret

    @Test("Treat as Secret masks the whole preview, keeps nothing readable, and teaches this exact text")
    func whenTreatedAsSecret_thenMaskedAndLearned() async throws {
        let (service, container) = try make()
        let clip = try await copied("the vault code is under the mat", into: service, container)

        #expect(try await service.treatAsSecret(id: clip.id) == .saved)

        let hidden = try fresh(clip.id, container)
        #expect(hidden.sensitivity == .markedSecret)
        #expect(hidden.previewText == "••••")
        #expect(hidden.previewCiphertext == nil)
        #expect(hidden.embeddingData == nil)
        #expect(service.learnedRules.all().contains(.secretValue, clip.contentHash))
    }

    @Test("undoing Treat as Secret shows the text again and forgets the rule; redo teaches it again")
    func whenTreatAsSecretIsUndone_thenTheRuleIsForgotten() async throws {
        let (service, container) = try make()
        let clip = try await copied("the vault code is under the mat", into: service, container)
        try await service.treatAsSecret(id: clip.id)

        let undone = try await service.undo()

        #expect(undone?.label == .treatAsSecret)
        #expect(try fresh(clip.id, container).sensitivityRaw == nil)
        #expect(try fresh(clip.id, container).displayPreviewText == "the vault code is under the mat")
        #expect(service.learnedRules.all().isEmpty)
        try await service.redo()
        #expect(try fresh(clip.id, container).sensitivity == .markedSecret)
        #expect(service.learnedRules.all().contains(.secretValue, clip.contentHash))
    }

    @Test("an edit keeps a text the person hid hidden")
    func whenAHiddenTextIsEdited_thenItStaysHidden() async throws {
        let (service, container) = try make()
        let clip = try await copied("the vault code is under the mat", into: service, container)
        try await service.treatAsSecret(id: clip.id)

        try await service.updateText(id: clip.id, text: "the vault code is in the drawer")

        #expect(try fresh(clip.id, container).sensitivity == .markedSecret)
    }

    @Test("with learning off the clip is hidden and nothing is taught")
    func whenLearningIsOff_thenOnlyTheClipChanges() async throws {
        let (service, container) = try make(learns: false)
        let clip = try await copied("the vault code is under the mat", into: service, container)

        try await service.treatAsSecret(id: clip.id)

        #expect(try fresh(clip.id, container).sensitivity == .markedSecret)
        #expect(service.learnedRules.all().isEmpty)
    }

    // MARK: Not a Secret

    @Test("Not a Secret shows a heuristic mask, seals the preview, and teaches the heuristics to skip the text")
    func whenNotASecret_thenShownSealedAndLearned() async throws {
        let (service, container) = try make()
        let clip = try await copied(token, into: service, container)
        #expect(clip.sensitivity == .apiKey)

        #expect(try await service.showAsNotSecret(id: clip.id) == .saved)

        let shown = try fresh(clip.id, container)
        #expect(shown.sensitivityRaw == nil)
        #expect(shown.previewText.isEmpty)
        #expect(shown.previewCiphertext != nil)
        #expect(shown.displayPreviewText == token)
        #expect(service.learnedRules.all().contains(.notSecretValue, clip.contentHash))
        try await service.undo()
        #expect(try fresh(clip.id, container).sensitivity == .apiKey)
        #expect(service.learnedRules.all().isEmpty)
    }

    @Test("Not a Secret is refused for what an exact matcher finds", arguments: [
        "4242 4242 4242 4242", "$2b$12$abcdefghijklmnopqrstuvwxyz0123456789ABCDEF",
        "ghp_abcdefghijklmnopqrstuvwxyz123456"
    ])
    func whenAHardSecret_thenNotASecretIsRefused(text: String) async throws {
        let (service, container) = try make()
        let clip = try await copied(text, into: service, container)
        let category = clip.sensitivity

        #expect(try await service.showAsNotSecret(id: clip.id) == .stillSecret)
        #expect(try fresh(clip.id, container).sensitivity == category)
        #expect(service.learnedRules.all().isEmpty)
        #expect(service.undoHistory.recordedCount == 0)
    }

    @Test("Not a Secret on a text the person hid forgets the rule and teaches nothing new")
    func whenAHiddenTextIsShown_thenOnlyItsRuleGoes() async throws {
        let (service, container) = try make()
        let clip = try await copied("the vault code is under the mat", into: service, container)
        try await service.treatAsSecret(id: clip.id)

        #expect(try await service.showAsNotSecret(id: clip.id) == .saved)

        #expect(try fresh(clip.id, container).sensitivityRaw == nil)
        #expect(service.learnedRules.all().isEmpty)
    }

    // MARK: Mark as Sensitive

    @Test("Mark as Sensitive on a link covers its site; undoing it forgets the site")
    func whenALinkIsMarkedSensitive_thenItsSiteIsLearnedUntilUndone() async throws {
        let (service, container) = try make()
        let clip = try await copied("https://news.example/today", into: service, container)
        let context = ModelContext(container)
        let item = try #require(context.fetch(FetchDescriptor<ClipboardItem>()).first)
        let editor = ClipEditor(
            context: context, historyStore: nil, report: { _, body in try? body() }, didEdit: {},
            undoHistory: service.undoHistory, learnedRules: service.learnedRules
        )

        editor.toggleSensitive(item)

        #expect(item.isNSFW)
        #expect(service.learnedRules.all().contains(.coverHost, "news.example"))
        let undone = try await service.undo()
        #expect(undone?.label == .changeClip(.sensitive))
        #expect(try !fresh(clip.id, container).isNSFW)
        #expect(service.learnedRules.all().isEmpty)
    }

    // MARK: Offered, and wiped

    @Test("a clip offers the choice that fits it", arguments: [
        (ClipboardType.text, nil as String?, false, SecretChoice.treatAsSecret as SecretChoice?),
        (.code, nil, false, .treatAsSecret),
        (.text, "api_key", false, .notASecret),
        (.text, "marked_secret", false, .notASecret),
        (.text, "credit_card", false, nil),
        (.text, "credential", false, nil),
        (.text, nil, true, nil),
        (.url, nil, false, nil),
        (.image, nil, false, nil)
    ])
    func whenAClip_thenItOffersTheFittingChoice(
        type: ClipboardType, raw: String?, pending: Bool, expected: SecretChoice?
    ) {
        #expect(SecretChoice.offered(type: type, sensitivityRaw: raw, analysisPending: pending) == expected)
    }

    @Test("Clear Everything forgets every learned rule")
    func whenEverythingIsCleared_thenTheRulesGo() async throws {
        let (service, container) = try make()
        let clip = try await copied("the vault code is under the mat", into: service, container)
        try await service.treatAsSecret(id: clip.id)

        _ = try await service.clearEverything()

        #expect(service.learnedRules.all().isEmpty)
    }
}
