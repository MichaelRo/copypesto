// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Synchronization
import Testing
@testable import PestoCore

@Suite("Show on a learned text rule asks first, reads the live history, and never stores the text (ADR 0093)")
@MainActor
struct LearnedRulePeekTests {
    private func capture(_ text: String) -> PasteboardCapture {
        let payload = Data(text.utf8)
        return PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: payload, payloadString: text,
            contentHash: payload.sha256Hex
        )
    }

    private func rulesURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("peek-\(UUID().uuidString)").appendingPathComponent("learned-sensitivity.sealed")
    }

    private func make(url: URL? = nil) throws -> (StorageService, ModelContainer) {
        let container = try ModelContainerSetup.makeInMemory()
        let url = url ?? rulesURL()
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.learnedRules = LearnedRuleStore(fileURL: url, isEnabled: { true })
        })
        return (service, container)
    }

    private func copy(_ text: String, into service: StorageService, _ container: ModelContainer) async throws
        -> ClipboardItem
    {
        try await service.ingest(capture(text))
        await service.waitForBackgroundWork()
        return try #require(ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first)
    }

    private func peek(
        _ service: StorageService, grants: Bool, grace: AuthenticationGrace = AuthenticationGrace()
    )
    -> LearnedRulePeek {
        service.learnedRulePeek(authenticator: StubUserAuthenticator(available: true, grants: grants), grace: grace)
    }

    @Test("without authentication no text is returned and the history is not even asked")
    func whenRuleIsShownWithoutAuthentication_thenNoTextIsReturned() async {
        let asked = Mutex(0)
        let denied = LearnedRulePeek(
            authenticator: StubUserAuthenticator(available: true, grants: false), grace: AuthenticationGrace()
        ) { _ in
            asked.withLock { $0 += 1 }
            return LearnedRuleClipText(clipID: UUID(), text: "secret text")
        }

        let outcome = await denied.show(contentHash: "any")

        #expect(outcome == .notAuthenticated)
        #expect(asked.withLock { $0 } == 0)
    }

    @Test("a device that cannot authenticate at all cannot show")
    func whenNoWayToAuthenticate_thenNothingIsShown() async {
        let unavailable = LearnedRulePeek(
            authenticator: StubUserAuthenticator(available: false, grants: true), grace: AuthenticationGrace()
        ) { _ in LearnedRuleClipText(clipID: UUID(), text: "x") }

        #expect(!unavailable.canAuthenticate)
        #expect(await unavailable.show(contentHash: "h") == .notAuthenticated)
    }

    @Test("an open authentication window is honored, so the person is not asked twice")
    func whenGraceIsOpen_thenShowDoesNotAskAgain() async throws {
        let (service, container) = try make()
        let clip = try await copy("the vault code is under the mat", into: service, container)
        let grace = AuthenticationGrace()
        grace.record()

        let outcome = await peek(service, grants: false, grace: grace).show(contentHash: clip.contentHash)

        #expect(outcome == .text("the vault code is under the mat", clipID: clip.id))
    }

    @Test("a rule whose hash matches a live clip shows at most 500 characters of it")
    func whenRuleHashMatchesLiveClip_thenShowReturnsAtMost500Characters() async throws {
        let (service, container) = try make()
        let long = String(repeating: "abcdefghij", count: 120)
        let clip = try await copy(long, into: service, container)

        let outcome = await peek(service, grants: true).show(contentHash: clip.contentHash)

        guard case let .text(text, clipID) = outcome else {
            Issue.record("expected text, got \(outcome)")
            return
        }
        #expect(text.count == 500)
        #expect(text == String(long.prefix(500)))
        #expect(clipID == clip.id)
    }

    @Test("a rule whose hash matches no live clip says it is not in the history")
    func whenRuleHashMatchesNoClip_thenShowSaysNotInHistory() async throws {
        let (service, container) = try make()
        let clip = try await copy("short lived", into: service, container)
        try await service.deleteItems(ids: [clip.id], reason: .user, recordsUndo: false)

        #expect(await peek(service, grants: true).show(contentHash: clip.contentHash) == .notInHistory)
        #expect(await peek(service, grants: true).show(contentHash: "no-such-hash") == .notInHistory)
    }

    @Test("a clip held in a collection locked on this device is not offered")
    func whenOnlyHolderIsInALockedCollection_thenNotInHistory() async throws {
        let (service, container) = try make()
        let clip = try await copy("kept in a locked collection", into: service, container)
        let board = UUID()

        let found = try await service.learnedRuleClip(contentHash: clip.contentHash, locked: [], limit: 500)
        #expect(found?.clipID == clip.id)
        let context = ModelContext(container)
        let item = try #require(context.fetch(FetchDescriptor<ClipboardItem>()).first)
        item.collectionID = board
        try context.saveOrRollback()

        let hidden = try await service.learnedRuleClip(contentHash: clip.contentHash, locked: [board], limit: 500)
        #expect(hidden == nil)
    }

    @Test("the sealed rules file holds the keyed hash and never the clip's text")
    func whenRulesFileIsWritten_thenItHoldsNoClipText() async throws {
        let url = rulesURL()
        let (service, container) = try make(url: url)
        let text = "the vault code is under the mat"
        let clip = try await copy(text, into: service, container)
        try await service.treatAsSecret(id: clip.id)
        service.learnedRules.waitForWrites()

        let onDisk = try Data(contentsOf: url)
        #expect(onDisk.range(of: Data("vault".utf8)) == nil)
        let opened = try #require(SealedFile(url: url).read())
        let plain = try #require(String(bytes: opened, encoding: .utf8))
        #expect(!plain.contains("vault"))
        #expect(!plain.contains("mat"))
        #expect(plain.contains(clip.contentHash))
    }
}
