// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Synchronization
import Testing
@testable import PestoCore

@Suite("Treat as Secret, Not a Secret and Mark as Sensitive, with what they teach (ADR 0003)")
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
        #expect(hidden.previewText.isEmpty && hidden.legacySensitivityMaskedPreview == nil)
        #expect(hidden.previewCiphertext != nil)
        #expect(hidden.displayPreviewText == "••••")
        #expect(hidden.sensitivityMaskedPreview == "••••")
        #expect(hidden.embeddingData == nil)
        #expect(service.learnedRules.all().contains(.secretValue, clip.contentHash))
    }

    @Test("undoing Treat as Secret shows the text again and forgets the rule; redo teaches it again")
    func whenTreatAsSecretIsUndone_thenTheRuleIsForgotten() async throws {
        let (service, container) = try make()
        let clip = try await copied("the vault code is under the mat", into: service, container)
        try await service.treatAsSecret(id: clip.id)

        let undone = try await service.undo()

        #expect(undone?.label == .treatAsSecret(1))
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

    @Test("editing a snippet the person hid keeps it hidden")
    func whenAHiddenSnippetIsEdited_thenItStaysHidden() async throws {
        let (service, container) = try make()
        let clip = try await copied("the vault code is under the mat", into: service, container)
        _ = try await service.convertToSnippet(id: clip.id, title: "Vault", text: "the vault code is under the mat")
        try await service.treatAsSecret(id: clip.id)

        #expect(try await service.updateText(id: clip.id, text: "the vault code is in the drawer") == .saved)

        let edited = try fresh(clip.id, container)
        #expect(edited.sensitivity == .markedSecret)
        #expect(edited.previewText.isEmpty && edited.legacySensitivityMaskedPreview == nil)
        #expect(edited.displayPreviewText == "••••")
    }

    @Test("Treat as Secret hides every clip that holds the same text, and Undo shows them all again")
    func whenTwinsHoldTheText_thenAllAreHiddenAndUndoneTogether() async throws {
        let (service, container) = try make()
        let first = try await copied("the vault code is under the mat", into: service, container)
        try await service.ingest(capture("a different note"))
        await service.waitForBackgroundWork()
        let second = try #require(ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
            .first { $0.id != first.id })
        _ = try await service.updateText(id: second.id, text: "the vault code is under the mat")

        try await service.treatAsSecret(id: first.id)

        #expect(try fresh(first.id, container).sensitivity == .markedSecret)
        #expect(try fresh(second.id, container).sensitivity == .markedSecret)
        try await service.undo()
        #expect(try fresh(first.id, container).sensitivityRaw == nil)
        #expect(try fresh(second.id, container).sensitivityRaw == nil)
    }

    @Test("a search vector that arrives after Treat as Secret is not stored")
    func whenAVectorArrivesAfterHiding_thenItIsDropped() async throws {
        let (service, container) = try make()
        let clip = try await copied("the vault code is under the mat", into: service, container)
        try await service.treatAsSecret(id: clip.id)

        try await service.storeEmbedding(itemID: clip.id, contentHash: clip.contentHash, embeddingData: Data([1, 2, 3]))

        #expect(try fresh(clip.id, container).embeddingData == nil)
    }

    @Test("a backup brings a hidden text back hidden on another device")
    func whenRestoredElsewhere_thenATreatedSecretStaysHidden() async throws {
        let (source, sourceContainer) = try make()
        let (target, targetContainer) = try make()
        let clip = try await copied("the vault code is under the mat", into: source, sourceContainer)
        try await source.treatAsSecret(id: clip.id)
        let export = try await source.backupRecords(includeSensitive: true)
        let key = BackupKey.generate()
        let file = try BackupFile.write(
            records: export.records, origin: BackupOrigin(sequence: 1, deviceID: "test", createdAt: Date()),
            key: key, passphrase: "correct horse battery staple", iterations: 1000
        )

        _ = try await target.restore(BackupFile.read(file, credential: .recoveryKey(key)))

        let restored = try #require(ModelContext(targetContainer).fetch(FetchDescriptor<ClipboardItem>()).first)
        #expect(restored.sensitivity == .markedSecret)
        #expect(restored.previewText.isEmpty && restored.legacySensitivityMaskedPreview == nil)
        #expect(restored.displayPreviewText == "••••")
    }

    @Test("redo after learning was turned off hides the clip again but teaches nothing")
    func whenRedoneWithLearningOff_thenNothingIsTaught() async throws {
        let learns = Mutex(true)
        let container = try ModelContainerSetup.makeInMemory()
        let rules = LearnedRuleStore(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("secret-choice-\(UUID().uuidString)").appendingPathComponent("rules.sealed"),
            isEnabled: { learns.withLock { $0 } }
        )
        let service = StorageService(modelContainer: container, environment: .testing { $0.learnedRules = rules })
        let clip = try await copied("the vault code is under the mat", into: service, container)
        try await service.treatAsSecret(id: clip.id)
        try await service.undo()
        learns.withLock { $0 = false }

        try await service.redo()

        #expect(try fresh(clip.id, container).sensitivity == .markedSecret)
        #expect(rules.all().isEmpty)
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

        #expect(try await service.notASecretRefusal(id: clip.id) == .stillSecret)
        #expect(try await service.showAsNotSecret(id: clip.id) == .stillSecret)
        #expect(try fresh(clip.id, container).sensitivity == category)
        #expect(service.learnedRules.all().isEmpty)
        #expect(service.undoHistory.recordedCount == 0)
    }

    @Test(
        "confirmed Not a Secret unmasks a hard match for that clip only without weakening global matchers",
        arguments: [
            "4242 4242 4242 4242", "$2b$12$abcdefghijklmnopqrstuvwxyz0123456789ABCDEF",
            "ghp_abcdefghijklmnopqrstuvwxyz123456"
        ]
    )
    func whenHardSecretConfirmed_thenUnmasksOnlyThatClipWithoutRelaxingGlobalMatchers(text: String) async throws {
        let (service, container) = try make()
        let clip = try await copied(text, into: service, container)
        let originalCategory = clip.sensitivity

        #expect(try await service.notASecretPolicy(id: clip.id) == .confirmHardMatch)
        #expect(try await service.showAsNotSecret(id: clip.id, confirmedHardMatch: true) == .saved)

        let shown = try fresh(clip.id, container)
        #expect(shown.sensitivityRaw == nil)
        #expect(shown.metadata.shownByChoice == true)
        #expect(shown.displayPreviewText == text)
        #expect(service.learnedRules.all().isEmpty)

        // Undo re-masks the clip cleanly.
        try await service.undo()
        #expect(try fresh(clip.id, container).sensitivity == originalCategory)
        #expect(service.learnedRules.all().isEmpty)
    }

    @Test("temporary password-manager credential clips stay excluded even when confirmed")
    func whenCredentialClip_thenEvenConfirmedNotASecretIsRefused() async throws {
        let (service, container) = try make()
        let clip = try await copied("some-regular-looking-value", into: service, container)
        let context = ModelContext(container)
        let stored = try #require(context.fetch(FetchDescriptor<ClipboardItem>()).first)
        stored.sensitivityRaw = SensitivityCategory.credential.rawValue
        stored.updateMetadata { $0.isConcealedCopy = true }
        try context.saveOrRollback()

        #expect(try await service.notASecretPolicy(id: clip.id) == .refuse(.stillSecret))
        #expect(try await service.showAsNotSecret(id: clip.id, confirmedHardMatch: true) == .stillSecret)
    }

    @Test("Treat as Secret and Not a Secret work on pictures and purge recognized text files")
    func whenPictureMarkedAsSecret_thenMaskedAndRecognizedTextPurged() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let ocrDir = FileManager.default.temporaryDirectory.appendingPathComponent("secret-ocr-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: ocrDir) }
        let ocrStore = RecognizedTextStore(directory: ocrDir)
        let longText = String(repeating: "Confidential board notes ", count: 30)

        struct FixedOCR: TextRecognizing {
            let text: String
            func recognize(imageData _: Data) async -> String? {
                text
            }
        }

        let service = StorageService(modelContainer: container, environment: .testing {
            $0.textRecognizer = FixedOCR(text: longText)
            $0.recognizedTexts = ocrStore
        })
        let gif = SeedFixtures.animatedGIFData(side: 16)
        let id = UUID()
        try await service.ingest(
            PasteboardCapture(
                typeIdentifier: "com.compuserve.gif", payload: gif, timestamp: .now, contentHash: gif.sha256Hex
            ),
            preferredItemID: id
        )
        await service.waitForBackgroundWork()

        let before = try fresh(id, container)
        before.updateMetadata { $0.pendingGIFSourceURL = "https://media.giphy.com/media/secret/giphy.gif" }
        try before.modelContext?.saveOrRollback()
        #expect(before.sensitivityRaw == nil)
        #expect(ocrStore.exists(for: id))
        #expect(SecretChoice.offered(for: before) == .treatAsSecret)

        #expect(try await service.treatAsSecret(id: id) == .saved)
        let hidden = try fresh(id, container)
        #expect(hidden.sensitivity == .markedSecret)
        #expect(hidden.metadata.pendingGIFSourceURL == nil)
        #expect(!ocrStore.exists(for: id))
        #expect(SecretChoice.offered(for: hidden) == .notASecret)

        #expect(try await service.showAsNotSecret(id: id) == .saved)
        let shown = try fresh(id, container)
        #expect(shown.sensitivityRaw == nil)
        #expect(shown.metadata.shownByChoice == true)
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
            undoHistory: service.undoHistory, learnedRules: service.learnedRules,
            isLocked: { false }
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
        (.image, nil, false, .treatAsSecret),
        (.text, "api_key", false, .notASecret),
        (.text, "marked_secret", false, .notASecret),
        (.text, "credit_card", false, .notASecret),
        (.image, "marked_secret", false, .notASecret),
        (.image, "credit_card", false, .notASecret),
        (.text, "credential", false, nil),
        (.text, nil, true, nil),
        (.url, nil, false, nil)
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
