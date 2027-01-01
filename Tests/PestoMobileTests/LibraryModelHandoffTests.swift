// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore
@testable import PestoMobile

@Suite("LibraryModel Ask search reset")
@MainActor
struct LibraryModelHandoffTests {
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
