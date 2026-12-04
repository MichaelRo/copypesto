// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("Show in History focuses its clip on that opening only", .serialized)
    @MainActor
    struct PendingClipFocusTests {
        @Test("a clip the shelf never showed is not focused on a later opening")
        func whenShelfClosesBeforeShowingTheClip_thenTheFocusRequestIsDropped() {
            let state = AppState()
            state.prepareToShowClip(UUID())
            state.isOverlayVisible = true

            state.close()

            #expect(state.pendingFocusClipID == nil)
        }
    }
}
