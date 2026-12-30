// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("A clip dropped on the new-collection or Pinned chip", .serialized)
    @MainActor
    struct NewCollectionDropTests {
        @Test("the drop opens the creator with the clip and ends the drag")
        func whenClipIsDroppedOnPlus_thenCreatorOpensAndTheDragEnds() {
            let state = AppState()
            let clip = UUID()
            state.isDragging = true
            state.draggingItemID = clip

            #expect(state.takeDroppedClipForNewCollection())
            #expect(state.pendingNewCollectionClipIDs == [clip])
            #expect(state.isCreatingCollection)
            #expect(state.draggingItemID == nil)
            #expect(!state.isDragging)
        }

        @Test("a drop with no clip being dragged is refused and still ends the drag")
        func whenNothingIsBeingDragged_thenTheDropIsRefusedAndTheDragEnds() {
            let state = AppState()
            state.isDragging = true

            #expect(!state.takeDroppedClipForNewCollection())
            #expect(!state.isCreatingCollection)
            #expect(!state.isDragging)
        }

        @Test("dropping a clip on the Pinned chip pins it with Undo and clears drag state")
        func whenClipIsDroppedOnPinnedChip_thenClipIsPinnedAndUndoable() async throws {
            let container = try ModelContainerSetup.makeInMemory()
            let history = UndoHistory()
            let context = container.mainContext
            let item = ClipboardItem(
                type: .text,
                previewText: "Pin me",
                contentHash: "pin-drop-1",
                byteSize: 6,
                deviceID: "test",
                sequenceNumber: 1
            )
            context.insert(item)
            try context.save()

            let state = AppState()
            let service = StorageService(modelContainer: container, environment: .testing {
                $0.undoHistory = history
            })
            state.historyContainer = container
            state.storageService = service
            state.isDragging = true
            state.draggingItemID = item.id

            #expect(state.pinDroppedClip(in: context))
            #expect(item.isPinned)
            #expect(state.draggingItemID == nil)
            #expect(!state.isDragging)

            _ = try await service.undo()
            let itemID = item.id
            let refetched = try #require(
                ModelContext(container).fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID }))
                    .first
            )
            #expect(!refetched.isPinned)
        }

        @Test(
            "dropping a collected clip on Pinned uncollects and pins it in one undoable step, and templates are refused"
        )
        func whenCollectedClipOrTemplateDroppedOnPinned_thenUncollectsOrRefuses() async throws {
            let container = try ModelContainerSetup.makeInMemory()
            let history = UndoHistory()
            let context = container.mainContext
            let board = Pinboard(name: "Work", symbolName: "folder", colorHex: "#2F7A49", sortOrder: 0)
            context.insert(board)
            let collected = ClipboardItem(
                type: .text,
                previewText: "Collected clip",
                contentHash: "pin-drop-collected",
                byteSize: 14,
                deviceID: "test",
                sequenceNumber: 1,
                collectionID: board.id
            )
            let template = ClipboardItem(
                type: .text,
                previewText: "Hello {{name}}",
                contentHash: "pin-drop-template",
                byteSize: 14,
                deviceID: "test",
                sequenceNumber: 2,
                collectionID: board.id,
                isPinned: true
            )
            context.insert(collected)
            context.insert(template)
            try context.save()

            let state = AppState()
            let service = StorageService(modelContainer: container, environment: .testing {
                $0.undoHistory = history
            })
            state.historyContainer = container
            state.storageService = service

            state.isDragging = true
            state.draggingItemID = collected.id
            #expect(state.pinDroppedClip(in: context))
            #expect(collected.isPinned)
            #expect(collected.collectionID == nil)

            _ = try await service.undo()
            let collectedID = collected.id
            let refetched = try #require(
                ModelContext(container)
                    .fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == collectedID }))
                    .first
            )
            #expect(!refetched.isPinned)
            #expect(refetched.collectionID == board.id)

            state.isDragging = true
            state.draggingItemID = template.id
            #expect(!state.pinDroppedClip(in: context))
            #expect(template.collectionID == board.id)
            #expect(state.draggingItemID == nil)
            #expect(!state.isDragging)
        }

        @Test("dropping a clip on Pinned while locked refuses the pin and clears drag state")
        func whenLockedAndDroppedOnPinnedChip_thenPinIsRefused() throws {
            let wasLockedSetting = AppDefaults.store.value(for: Setting.biometricLockEnabled)
            AppDefaults.store.set(true, for: Setting.biometricLockEnabled)
            defer { AppDefaults.store.set(wasLockedSetting, for: Setting.biometricLockEnabled) }

            let container = try ModelContainerSetup.makeInMemory()
            let context = container.mainContext
            let item = ClipboardItem(
                type: .text,
                previewText: "Locked clip",
                contentHash: "pin-drop-locked",
                byteSize: 11,
                deviceID: "test",
                sequenceNumber: 1
            )
            context.insert(item)
            try context.save()

            let state = AppState()
            state.historyContainer = container
            state.lockHistory()
            state.isDragging = true
            state.draggingItemID = item.id

            #expect(!state.pinDroppedClip(in: context))
            #expect(!item.isPinned)
            #expect(state.draggingItemID == nil)
            #expect(!state.isDragging)
        }

        @Test("dropping a clip from an opened locked collection onto Pinned refuses extraction")
        func whenClipInOpenedLockedCollectionDroppedOnPinned_thenRefused() throws {
            let container = try ModelContainerSetup.makeInMemory()
            let context = container.mainContext
            let lockedBoard = Pinboard(name: "Vault", symbolName: "lock", colorHex: "#2F7A49", sortOrder: 0)
            context.insert(lockedBoard)
            let item = ClipboardItem(
                type: .text,
                previewText: "Vault clip",
                contentHash: "pin-drop-vault",
                byteSize: 10,
                deviceID: "test",
                sequenceNumber: 1,
                collectionID: lockedBoard.id
            )
            context.insert(item)
            try context.save()

            let previousLocked = AppDefaults.store.value(for: Setting.lockedCollections)
            AppDefaults.store.set(LockedCollections.encode([lockedBoard.id]), for: Setting.lockedCollections)
            defer { AppDefaults.store.set(previousLocked, for: Setting.lockedCollections) }

            let state = AppState()
            state.historyContainer = container
            state.selectedCollectionID = lockedBoard.id
            state.openedLockedCollections.insert(lockedBoard.id)
            state.isDragging = true
            state.draggingItemID = item.id

            #expect(!state.pinDroppedClip(in: context))
            #expect(!item.isPinned)
            #expect(item.collectionID == lockedBoard.id)
        }
    }
}
