// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("A clip dropped on the new-collection button", .serialized)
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
    }
}
