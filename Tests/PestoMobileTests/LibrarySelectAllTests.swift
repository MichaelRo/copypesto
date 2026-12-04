// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoMobile

@Suite("Select All and Deselect All in the library")
@MainActor
struct LibrarySelectAllTests {
    @Test("a selection the same size as the results but made of other clips is not everything")
    func whenSelectionMatchesCountButNotTheResults_thenEverythingIsNotSelected() {
        let model = LibraryModel()
        let shown = [UUID(), UUID()]
        model.visibleResultIDs = shown
        model.selectAll([shown[0], UUID()])

        #expect(!model.selectsEveryVisibleResult)
    }

    @Test("every result selected, even with clips selected before a search, is everything")
    func whenEveryResultIsSelected_thenEverythingIsSelected() {
        let model = LibraryModel()
        let shown = [UUID(), UUID()]
        model.selectAll(shown + [UUID()])
        model.visibleResultIDs = shown

        #expect(model.selectsEveryVisibleResult)
    }

    @Test("an empty library has nothing to deselect")
    func whenNothingIsShown_thenEverythingIsNotSelected() {
        #expect(!LibraryModel().selectsEveryVisibleResult)
    }
}
