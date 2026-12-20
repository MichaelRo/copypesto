// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("A card is drawn again once every edited clip holds its new text", .serialized)
@MainActor
struct TextArrivalTests {
    private let first = UUID()
    private let second = UUID()

    @Test("one clip that moved is not enough while another edited clip still shows its old text")
    func whenOnlySomeClipsChanged_thenTheTextHasNotArrived() {
        let old = [first: "a", second: "b"]
        #expect(!TextArrival.hasArrived(old) { $0 == first ? "a2" : "b" })
        #expect(TextArrival.hasArrived(old) { $0 == first ? "a2" : "b2" })
    }

    @Test("a clip that is gone (deleted, or its model left its context) counts as arrived and is never read")
    func whenAClipIsGone_thenItCountsAsArrived() {
        #expect(TextArrival.hasArrived([first: "a"]) { _ in nil })
        #expect(TextArrival.hasArrived([:]) { _ in "anything" })
    }

    @Test("the next Undo and Redo of a text edit name the clips they change, and nothing else does")
    func whenATextEditIsUndoable_thenItsClipsAreNamed() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let history = UndoHistory()
        let service = StorageService(modelContainer: container, environment: .testing { $0.undoHistory = history })
        let payload = Data("before the edit".utf8)
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: payload, payloadString: "before the edit",
            contentHash: Data(SHA256.hash(data: payload)).hexString
        ))
        let id = try #require(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first?.id)
        #expect(history.undoReplacedClipIDs.isEmpty)

        try await service.updateText(id: id, text: "after the edit")
        #expect(history.undoReplacedClipIDs == [id])
        #expect(history.redoReplacedClipIDs.isEmpty)

        try await service.undo()
        #expect(history.redoReplacedClipIDs == [id])

        try await service.deleteItems(ids: [id], reason: .user)
        #expect(history.undoReplacedClipIDs.isEmpty, "a delete replaces no text")
    }

    @Test("drawnKey changes when metadata nonce, pin, NSFW, hotkey, collection, or expiry changes")
    func whenClipFieldsChange_thenDrawnKeyChanges() {
        let item = ClipboardItem(
            type: .text,
            previewText: "hello",
            contentHash: "hash-1",
            byteSize: 5,
            deviceID: "dev",
            sequenceNumber: 1
        )
        let baseline = TextArrival.drawnKey(of: item)

        item.metadataNonce = Data([1, 2, 3])
        #expect(TextArrival.drawnKey(of: item) != baseline)
        item.metadataNonce = nil
        #expect(TextArrival.drawnKey(of: item) == baseline)

        item.isPinned = true
        #expect(TextArrival.drawnKey(of: item) != baseline)
        item.isPinned = false

        item.isNSFW = true
        #expect(TextArrival.drawnKey(of: item) != baseline)
        item.isNSFW = false

        item.pinnedHotkeyIndex = 2
        #expect(TextArrival.drawnKey(of: item) != baseline)
        item.pinnedHotkeyIndex = nil

        item.collectionID = UUID()
        #expect(TextArrival.drawnKey(of: item) != baseline)
        item.collectionID = nil

        item.expiresAt = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(TextArrival.drawnKey(of: item) != baseline)
        item.expiresAt = nil
        #expect(TextArrival.drawnKey(of: item) == baseline)

        item.analysisPending = true
        #expect(TextArrival.drawnKey(of: item) != baseline)
        item.analysisPending = false
        #expect(TextArrival.drawnKey(of: item) == baseline)

        item.byteSize = 999
        #expect(TextArrival.drawnKey(of: item) != baseline)
        item.byteSize = 5
        #expect(TextArrival.drawnKey(of: item) == baseline)
    }

    @Test("HistoryRow filter scope detects analysisPending and byteSize updates for live card redraws")
    func whenAnalysisCompletesOrGIFUpgrades_thenHistoryRowScopeChanges() {
        let item = ClipboardItem(
            type: .image,
            previewText: "",
            contentHash: "img-hash",
            byteSize: 1024,
            deviceID: "dev",
            sequenceNumber: 1
        )
        item.analysisPending = true
        let pendingRow = HistoryRow(item, includingText: false)
        item.analysisPending = false
        let readyRow = HistoryRow(item, includingText: false)
        #expect(!pendingRow.hasSameFilterScope(as: readyRow))

        item.byteSize = 20_480
        let gifRow = HistoryRow(item, includingText: false)
        #expect(!readyRow.hasSameFilterScope(as: gifRow))
    }

    @Test("clipsEdited and sensitivityMarked expose their clip IDs for Undo and Redo redraws")
    func whenAnEditOrSensitivityMarkIsUndoable_thenItsClipsAreNamed() {
        let item = ClipboardItem(
            type: .text,
            previewText: "hello",
            contentHash: "hash-2",
            byteSize: 5,
            deviceID: "dev",
            sequenceNumber: 2
        )
        let before = ClipFieldState(item)
        var after = before
        after.mark = .red
        let edit = ClipEdit(id: item.id, before: before, after: after)
        #expect(edit != nil)
        let history = UndoHistory()

        if let edit {
            history.record(UndoEntry(.clipsEdited([edit])))
            #expect(history.undoReplacedClipIDs == [item.id])
            if let entry = history.takeUndo() {
                history.pushRedo(entry)
            }
            #expect(history.redoReplacedClipIDs == [item.id])

            history.record(UndoEntry(.sensitivityMarked([edit], .none)))
            #expect(history.undoReplacedClipIDs == [item.id])
        }
    }
}
