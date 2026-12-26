// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("New Collection from a menu or a drop, and bulk actions, are one Undo step each", .serialized)
@MainActor
struct NewCollectionUndoTests {
    private let container: ModelContainer
    private let service: StorageService
    private let history = UndoHistory()

    init() async throws {
        container = try ModelContainerSetup.makeInMemory()
        service = StorageService(modelContainer: container, environment: .testing { [history] in
            $0.undoHistory = history
        })
    }

    private var context: ModelContext {
        container.mainContext
    }

    private func ingest(_ texts: [String]) async throws -> [ClipboardItem] {
        for text in texts {
            try await service.ingest(PasteboardCapture(
                typeIdentifier: "public.utf8-plain-text", payload: Data(text.utf8), payloadString: text,
                timestamp: .now, contentHash: "hash-\(text)"
            ))
        }
        let all = try context.fetch(FetchDescriptor<ClipboardItem>())
        try #require(all.count == texts.count)
        return all
    }

    private func editor() -> ClipEditor {
        ClipEditor(
            context: context, historyStore: nil, report: { _, work in try? work() }, didEdit: {}, undoHistory: history,
            isLocked: { false }
        )
    }

    private func board(_ name: String = "Reading", smart: Bool = false) -> Pinboard {
        Pinboard(
            name: name, symbolName: "folder.fill", colorHex: "#2F8B4C", sortOrder: 0, isSmart: smart,
            smartPredicateData: nil, triggerBundleID: nil
        )
    }

    @Test("a new collection and the clips moved into it undo as one step, and redo does both again")
    func whenCreatedWithClips_thenOneUndoStep() async throws {
        let clips = try await ingest(["one", "two"])
        let new = board()
        let before = history.recordedCount

        try CollectionStore(context: context, undoHistory: history, isLocked: { false }).create(new, moving: clips)

        #expect(history.recordedCount == before + 1)
        #expect(clips.allSatisfy { $0.collectionID == new.id })
        #expect(history.undoLabel == .createCollection("Reading"))

        _ = try await service.undo()
        let fresh = ModelContext(container)
        #expect(try fresh.fetch(FetchDescriptor<Pinboard>()).isEmpty)
        #expect(try fresh.fetch(FetchDescriptor<ClipboardItem>()).allSatisfy { $0.collectionID == nil })

        _ = try await service.redo()
        let again = ModelContext(container)
        let boards = try again.fetch(FetchDescriptor<Pinboard>())
        #expect(boards.map(\.name) == ["Reading"])
        #expect(try again.fetch(FetchDescriptor<ClipboardItem>()).allSatisfy { $0.collectionID == boards.first?.id })
    }

    @Test("a smart collection takes no clips, even when asked")
    func whenSmartCollection_thenNoClipsAreMoved() async throws {
        let clips = try await ingest(["one"])

        try CollectionStore(context: context, undoHistory: history, isLocked: { false }).create(
            board("Smart", smart: true),
            moving: clips
        )

        #expect(clips.allSatisfy { $0.collectionID == nil })
    }

    @Test("smart collections are never move targets, and plain ones are")
    func whenFiltering_thenSmartCollectionsAreLeftOut() {
        let plain = board("Plain"), smart = board("Smart", smart: true)

        #expect(CollectionTargets.accepting([plain, smart]).map(\.name) == ["Plain"])
        #expect(CollectionTargets.accepts(isSmart: false))
        #expect(!CollectionTargets.accepts(isSmart: true))
    }

    @Test("Mark as Sensitive on several clips is one Undo step that takes every flag back")
    func whenSensitiveInBulk_thenOneUndoStep() async throws {
        let clips = try await ingest(["one", "two", "three"])
        let before = history.recordedCount

        editor().setSensitive(clips, to: true)

        #expect(history.recordedCount == before + 1)
        #expect(!clips.contains { !$0.isNSFW })
        _ = try await service.undo()
        #expect(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).allSatisfy { !$0.isNSFW })
    }

    @Test("marking a selection and pinning it are one Undo step each")
    func whenMarkedAndPinnedInBulk_thenOneStepEach() async throws {
        let clips = try await ingest(["one", "two"])
        let start = history.recordedCount

        editor().edit(clips) { $0.mark = .red }
        try await service.setPinned(ids: clips.map(\.id), pinned: true)

        #expect(history.recordedCount == start + 2)
        _ = try await service.undo()
        let afterPinUndo = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
        #expect(afterPinUndo.allSatisfy { !$0.isPinned && $0.mark == .red })
        _ = try await service.undo()
        #expect(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).allSatisfy { $0.mark == nil })
    }

    @Test("moving a selection into an existing collection is one Undo step")
    func whenMovedInBulk_thenOneStep() async throws {
        let clips = try await ingest(["one", "two"])
        let target = UUID()
        let start = history.recordedCount

        editor().edit(clips) { $0.collectionID = target }

        #expect(history.recordedCount == start + 1)
        _ = try await service.undo()
        #expect(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).allSatisfy {
            $0.collectionID == nil
        })
    }
}
