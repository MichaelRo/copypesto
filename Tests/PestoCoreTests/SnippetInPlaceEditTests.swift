// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("A snippet's text is edited in place through the revised text write (ADR 0120)", .serialized)
@MainActor
struct SnippetInPlaceEditTests {
    private let container: ModelContainer
    private let service: StorageService
    private let history = UndoHistory()

    init() throws {
        container = try ModelContainerSetup.makeInMemory()
        service = StorageService(modelContainer: container, environment: .testing { [history] in
            $0.undoHistory = history
        })
    }

    private func clip(_ id: UUID) throws -> ClipboardItem {
        try #require(ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first { $0.id == id })
    }

    private func snippet(_ text: String) async throws -> UUID {
        let id = try #require(try await service.addSnippet(text, title: "Reply"))
        await service.waitForBackgroundWork()
        return id
    }

    @Test("a snippet whose text reads as a link stays a text snippet")
    func whenSnippetTextReadsAsALink_thenItStaysText() async throws {
        let id = try await snippet("Order {{input:number}} is on its way")
        let started = try clip(id).contentHash

        let write = try await service.updateText(
            id: id, text: "https://example.com/orders/{{input:number}}", ifStillAt: started
        )

        guard case .written(.saved, _) = write else {
            Issue.record("expected a save, got \(write)")
            return
        }
        let after = try clip(id)
        #expect(after.type == .text)
        #expect(after.isTemplate)
    }

    @Test("removing the last placeholder saves, and the clip stays pinned but is no longer a snippet")
    func whenLastPlaceholderRemoved_thenSavedAsAPinnedClip() async throws {
        let id = try await snippet("Thanks, {{input:name}}!")
        let started = try clip(id).contentHash
        let recorded = history.recordedCount

        let write = try await service.updateText(id: id, text: "Thanks, everyone!", ifStillAt: started)

        guard case .written(.saved, _) = write else {
            Issue.record("expected a save, got \(write)")
            return
        }
        let after = try clip(id)
        #expect(after.isPinned)
        #expect(!after.isTemplate)
        #expect(history.recordedCount == recorded + 1, "one Undo takes it back")
    }

    @Test("a snippet edited into a secret is masked and stays pinned")
    func whenSnippetEditedIntoASecret_thenMaskedAndPinned() async throws {
        let id = try await snippet("Key for {{input:service}}")
        let started = try clip(id).contentHash

        _ = try await service.updateText(
            id: id, text: "Key for {{input:service}}: sk_" + "live_4f9a8b7c6d5e4f3a2b1c0d9e8f7a", ifStillAt: started
        )

        let after = try clip(id)
        #expect(after.sensitivityRaw != nil)
        #expect(after.isPinned)
    }

    @Test("a snippet edit over the size limit throws and changes nothing")
    func whenSnippetEditTooLarge_thenThrowsAndKeepsTheText() async throws {
        let id = try await snippet("Short {{date}}")
        let started = try clip(id).contentHash
        let huge = String(repeating: "a", count: ClipSizePolicy.maxTextBytes + 1) + "{{date}}"

        await #expect(throws: ClipSizePolicy.TooLarge.self) {
            try await service.updateText(id: id, text: huge, ifStillAt: started)
        }
        #expect(try clip(id).blob?.decryptedText() == "Short {{date}}")
    }

    @Test(
        "the Snippets collection appears when a pinned clip gains a placeholder and goes when the last snippet loses it"
    )
    func whenPinnedClipGainsOrLosesItsPlaceholder_thenSnippetsFollows() async throws {
        let id = try await snippet("Hi {{input:name}}")
        let snippetsID = PredicateRuleSet.snippetsCollectionID
        func hasSnippets() throws -> Bool {
            try ModelContext(container).fetch(FetchDescriptor<Pinboard>()).contains { $0.id == snippetsID }
        }
        #expect(try hasSnippets())

        _ = try await service.updateText(id: id, text: "Hi everyone", ifStillAt: clip(id).contentHash)
        #expect(try !hasSnippets(), "no snippet is left, so the collection made for them goes")

        _ = try await service.updateText(id: id, text: "Hi {{date}}", ifStillAt: clip(id).contentHash)
        #expect(try hasSnippets())
    }

    @Test("Undo of 'no longer a snippet' makes it a snippet again, Snippets collection included")
    func whenNoLongerASnippetUndone_thenSnippetsComesBack() async throws {
        let id = try await snippet("Hi {{input:name}}")
        let snippetsID = PredicateRuleSet.snippetsCollectionID
        _ = try await service.updateText(id: id, text: "Hi everyone", ifStillAt: clip(id).contentHash)

        _ = try await service.undo()

        #expect(try clip(id).isTemplate)
        #expect(try ModelContext(container).fetch(FetchDescriptor<Pinboard>()).contains { $0.id == snippetsID })
    }
}
