// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Edits while the history is locked")
@MainActor
struct LockedHistoryEditTests {
    private let container: ModelContainer
    private let service: StorageService
    private let history = UndoHistory()

    init() throws {
        container = try ModelContainerSetup.makeInMemory()
        service = StorageService(modelContainer: container, environment: .testing { [history] in
            $0.undoHistory = history
        })
    }

    private var store: CollectionStore {
        CollectionStore(context: container.mainContext, undoHistory: history, isLocked: { true })
    }

    private func editor(_ refused: @escaping (any Error) -> Void = { _ in }) -> ClipEditor {
        ClipEditor(
            context: container.mainContext, historyStore: nil,
            report: { _, work in do { try work() } catch { refused(error) } }, didEdit: {}, undoHistory: history,
            learnedRules: service.learnedRules, isLocked: { true }
        )
    }

    private func clip(_ text: String) async throws -> ClipboardItem {
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: Data(text.utf8), payloadString: text,
            timestamp: .now, contentHash: "hash-\(text)"
        ))
        return try #require(container.mainContext.fetch(FetchDescriptor<ClipboardItem>()).first)
    }

    private func savedBoards() throws -> [Pinboard] {
        try ModelContext(container).fetch(FetchDescriptor<Pinboard>())
    }

    private func board(_ name: String) -> Pinboard {
        Pinboard(name: name, symbolName: "folder", colorHex: "#112233", sortOrder: 0)
    }

    @Test("a collection is not renamed, added or created around a clip")
    func whenLocked_thenCollectionsStayAsTheyWere() async throws {
        let item = try await clip("hello")
        let work = board("Work")
        container.mainContext.insert(work)
        try container.mainContext.save()

        #expect(throws: HistoryLockedError()) { try store.edit(.edit, [work]) { work.name = "Changed" } }
        #expect(throws: HistoryLockedError()) { try store.insert(.duplicate, [board("Copy")]) }
        #expect(throws: HistoryLockedError()) { try store.create(board("New"), moving: [item]) }

        #expect(try savedBoards().map(\.name) == ["Work"])
        #expect(work.name == "Work")
        #expect(item.collectionID == nil)
        #expect(history.recordedCount == 0)
    }

    @Test("a clip is not edited, marked or covered, and the person is told")
    func whenLocked_thenClipsStayAsTheyWere() async throws {
        let item = try await clip("hello")
        item.sourceBundleID = "com.example.app"
        try container.mainContext.save()
        var refusals: [HistoryLockedError] = []
        let editor = editor { if let error = $0 as? HistoryLockedError { refusals.append(error) } }

        editor.edit(item) { $0.customTitle = "Changed" }
        editor.edit([item]) { $0.customTitle = "Changed" }
        editor.toggleSensitive(item)
        editor.setSensitive([item], to: true)
        editor.alwaysCoverClips(fromAppOf: item)

        #expect(item.customTitle == nil)
        #expect(!item.isNSFW)
        #expect(service.learnedRules.all().isEmpty)
        #expect(history.recordedCount == 0)
        #expect(refusals.count == 5)
    }

    @Test("a change the app derives is still written: capture and its analysis go on behind the lock")
    func whenLocked_thenDerivedChangesAreSaved() async throws {
        let item = try await clip("https://example.com")

        editor().applyDerived(to: item) { $0.linkPreviewFetched = true }

        let saved = try #require(ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first)
        #expect(saved.linkPreviewFetched)
    }
}
