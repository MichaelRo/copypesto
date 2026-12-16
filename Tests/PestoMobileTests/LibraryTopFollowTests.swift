// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoMobile

@Suite("The library stays at the top while new clips arrive")
struct LibraryTopFollowTests {
    private let older = UUID()
    private let oldest = UUID()
    private let arrived = UUID()

    @Test("a person at the newest card sees the clip that arrives above it")
    func whenAtTheTop_thenTheAnchorFollowsTheNewestClip() {
        let anchor = LibraryTopFollow.anchor(
            current: CardIdentity(id: older), previousFirst: older, newFirst: arrived
        )

        #expect(anchor == CardIdentity(id: arrived))
    }

    @Test("a grid that has not reported a position yet goes to the newest clip")
    func whenNoPositionYet_thenTheAnchorIsTheNewestClip() {
        #expect(LibraryTopFollow.anchor(current: nil, previousFirst: older, newFirst: arrived)
            == CardIdentity(id: arrived))
    }

    @Test("a person reading older clips keeps their place")
    func whenScrolledIntoOlderClips_thenTheAnchorStays() {
        let reading = CardIdentity(id: oldest)

        #expect(LibraryTopFollow.anchor(current: reading, previousFirst: older, newFirst: arrived) == reading)
    }

    @Test("an unchanged first clip, or an empty listing, leaves the position alone")
    func whenTheFirstClipIsTheSameOrGone_thenTheAnchorStays() {
        let top = CardIdentity(id: older)

        #expect(LibraryTopFollow.anchor(current: top, previousFirst: older, newFirst: older) == top)
        #expect(LibraryTopFollow.anchor(current: top, previousFirst: older, newFirst: nil) == top)
    }
}
