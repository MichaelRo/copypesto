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
    }
}
