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
