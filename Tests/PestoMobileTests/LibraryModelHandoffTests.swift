// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore
@testable import PestoMobile

@Suite("LibraryModel sheet handoff and Ask search reset")
@MainActor
struct LibraryModelHandoffTests {
    @Test("opening details from preview queues the detail until the preview sheet dismisses")
    func whenOpeningDetailsFromPreview_thenWaitsForDismiss() {
        let model = LibraryModel()
        let clipID = UUID()
        model.preview(clipID)
        #expect(model.previewClipID == clipID)

        model.openFromPreview(clipID)
        #expect(model.previewClipID == nil)
        #expect(model.openClipID == nil)
        #expect(model.pendingOpenAfterPreview == clipID)

        model.presentPendingDetailIfNeeded()
        #expect(model.pendingOpenAfterPreview == nil)
        #expect(model.openClipID == clipID)
    }

    @Test("a tapped picture's preview takes an open inspector along, and opens none when there is none")
    func whenAPictureIsTapped_thenAnOpenInspectorFollows() {
        let model = LibraryModel()
        let picture = UUID()
        model.previewFromCard(picture)
        #expect(model.previewClipID == picture)
        #expect(model.openClipID == nil)

        let other = UUID()
        model.previewClipID = nil
        model.open(other)
        model.previewFromCard(picture)
        #expect(model.previewClipID == picture)
        #expect(model.openClipID == picture)
    }

    @Test("ending search clears Ask filters and query so all clips return immediately")
    func whenEndingAskSearch_thenQueryAndFiltersClear() {
        let model = LibraryModel()
        model.openSearch("pictures from yesterday")
        model.apply(AskPestoQuery(keywords: "", types: [.image], range: .yesterday))
        #expect(model.isSearching)
        #expect(model.filter.hasAsk)

        model.isSearching = false
        model.endSearch()

        #expect(model.query.isEmpty)
        #expect(!model.filter.hasAnySearchFilter)
    }
}
