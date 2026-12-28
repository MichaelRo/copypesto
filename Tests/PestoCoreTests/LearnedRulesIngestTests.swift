// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Synchronization
import Testing
@testable import PestoCore

@Suite("A copy is judged with what the person taught on this device (ADR 0003)")
@MainActor
struct LearnedRulesIngestTests {
    private let token = "k3v9P2xLqR8nA7Fz1JbWmYsTcUe5Hg6XnMpZjQ4D"

    private func capture(_ text: String) -> PasteboardCapture {
        let payload = Data(text.utf8)
        return PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: payload, payloadString: text,
            contentHash: payload.sha256Hex
        )
    }

    private func make(
        mode: NSFWMode = .blur, strict: Bool = false
    ) throws
    -> (StorageService, ModelContainer) {
        let container = try ModelContainerSetup.makeInMemory()
        // A minute passes between copies, so a copy made again is not taken for the echo of the one before.
        let now = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.nsfwMode = { mode }
            $0.skipExplicitLinks = { strict }
            $0.clock = { now.withLock { $0 = $0.addingTimeInterval(60)
                return $0
            } }
        })
        return (service, container)
    }

    private func onlyClip(in container: ModelContainer) throws -> ClipboardItem {
        try #require(ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first)
    }

    /// Copies the text once to learn its stored hash, then deletes it, so the next copy is judged again.
    private func hashOfCopy(_ text: String, service: StorageService, container: ModelContainer) async throws -> String {
        try await service.ingest(capture(text))
        let clip = try onlyClip(in: container)
        try await service.deleteItems(ids: [clip.id], reason: .user, recordsUndo: false)
        return clip.contentHash
    }

    private func learn(_ kind: LearnedSensitivityRule.Kind, _ key: String, in service: StorageService) {
        service.learnedRules.apply(LearnedRuleChange(
            added: [LearnedSensitivityRule(kind: kind, key: key, learnedAt: .now)], removed: []
        ))
    }

    @Test("a text the person hid is masked when it is copied again, and nothing readable of it is stored")
    func whenAHiddenTextIsCopiedAgain_thenItIsMasked() async throws {
        let (service, container) = try make()
        let text = "lunch with the board on friday"
        try await learn(.secretValue, hashOfCopy(text, service: service, container: container), in: service)

        try await service.ingest(capture(text))

        let clip = try onlyClip(in: container)
        #expect(clip.sensitivity == .markedSecret)
        #expect(clip.sensitivityMaskedPreview == "••••")
        #expect(clip.previewText.isEmpty && clip.legacySensitivityMaskedPreview == nil)
        #expect(clip.previewCiphertext != nil)
        #expect(!clip.displayPreviewText.contains("board"))
    }

    @Test("a text the person showed is not masked by a heuristic when it is copied again")
    func whenAShownTextIsCopiedAgain_thenTheHeuristicSkipsIt() async throws {
        let (service, container) = try make()
        try await learn(.notSecretValue, hashOfCopy(token, service: service, container: container), in: service)

        try await service.ingest(capture(token))

        let clip = try onlyClip(in: container)
        #expect(clip.sensitivityRaw == nil)
        #expect(clip.displayPreviewText == token)
    }

    @Test("a card number stays masked even when its exact text was taught as not a secret")
    func whenAHardSecretIsTaughtAsShown_thenItStaysMasked() async throws {
        let (service, container) = try make()
        let card = "4242 4242 4242 4242"
        try await learn(.notSecretValue, hashOfCopy(card, service: service, container: container), in: service)

        try await service.ingest(capture(card))

        #expect(try onlyClip(in: container).sensitivity == .creditCard)
    }

    @Test("a link from a covered site is covered; one from a shown site is not")
    func whenSiteRules_thenLinksAreJudgedByThem() async throws {
        let (service, container) = try make()
        learn(.coverHost, "news.example", in: service)
        learn(.showHost, "example.com", in: service)

        try await service.ingest(capture("https://news.example/today"))
        try await service.ingest(capture("https://example.com/porn/video"))

        let clips = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
        let covered = Dictionary(uniqueKeysWithValues: clips.map { ($0.displayPreviewText, $0.isNSFW) })
        #expect(covered["https://news.example/today"] == true)
        #expect(covered["https://example.com/porn/video"] == false)
    }

    @Test("under Strict a covered site's link is stored covered, never refused")
    func whenStrictAndACoveredSite_thenTheLinkIsKeptCovered() async throws {
        let (service, container) = try make(strict: true)
        learn(.coverHost, "news.example", in: service)

        try await service.ingest(capture("https://news.example/today"))

        #expect(try onlyClip(in: container).isNSFW)
    }

    @Test("under Strict a shown site is not admitted past the address check")
    func whenStrictAndAShownSite_thenStrictStillRefuses() async throws {
        let (service, _) = try make(strict: true)
        learn(.showHost, "example.org", in: service)

        await #expect(throws: MediaAdmissionError.explicitLink) {
            try await service.ingest(capture("https://example.org/nsfw"))
        }
    }

    @Test("with learning off a copy is judged as if nothing was taught")
    func whenLearningIsOff_thenRulesDoNothing() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let rules = LearnedRuleStore(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("learned-off-\(UUID().uuidString)").appendingPathComponent("rules.sealed"),
            isEnabled: { false }
        )
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.nsfwMode = { .blur }
            $0.learnedRules = rules
        })
        rules.apply(LearnedRuleChange(
            added: [LearnedSensitivityRule(kind: .coverHost, key: "news.example", learnedAt: .now)], removed: []
        ))

        try await service.ingest(capture("https://news.example/today"))

        #expect(try !onlyClip(in: container).isNSFW)
    }

    @Test("an edited text is judged with the rules too")
    func whenATextIsEditedIntoAHiddenOne_thenItIsMasked() async throws {
        let (service, container) = try make()
        let text = "the vault code is under the mat"
        try await learn(.secretValue, hashOfCopy(text, service: service, container: container), in: service)
        try await service.ingest(capture("an ordinary note"))
        let clip = try onlyClip(in: container)

        try await service.updateText(id: clip.id, text: text)

        #expect(try onlyClip(in: container).sensitivity == .markedSecret)
    }

    @Test("adding a site rule retroactively covers matching existing link clips and returns the count (UX 26)")
    func whenSiteRuleAdded_thenExistingMatchingLinksAreCovered() async throws {
        let (service, container) = try make()
        try await service.ingest(capture("https://www.private.example/doc/1"))
        try await service.ingest(capture("https://private.example/doc/2"))
        try await service.ingest(capture("https://other.example/doc/3"))

        let covered = try await service.coverExistingClips(matchingSite: "private.example")

        #expect(covered.count == 2)
        let clips = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
        let matched = clips.filter { $0.displayPreviewText.contains("private.example") }
        let untouched = clips.filter { $0.displayPreviewText.contains("other.example") }
        #expect(matched.count == 2)
        #expect(matched.allSatisfy { $0.isNSFW && $0.metadata.alwaysCovered == true })
        #expect(untouched.allSatisfy { !$0.isNSFW && $0.metadata.alwaysCovered != true })
        // Re-running does not double-count already-covered clips.
        #expect(try await service.coverExistingClips(matchingSite: "private.example").isEmpty)
    }
}
