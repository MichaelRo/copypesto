// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("ShelfSearchFilters value semantics")
struct ShelfSearchFiltersTests {
    @Test("applying an AskPestoQuery sets every filter field, matches it, and clear resets to a fresh value")
    func whenApplyingAndClearingFilters_thenMatchesAndResetsCleanly() {
        var filters = ShelfSearchFilters()
        #expect(filters.isEmpty)

        let query = AskPestoQuery(
            keywords: "invoice",
            types: [.text, .url],
            range: .today,
            sensitiveOnly: true,
            remoteOnly: true
        )
        filters.apply(query)
        #expect(filters.types == ["text", "url"])
        #expect(filters.date == .today)
        #expect(filters.sensitiveOnly)
        #expect(filters.remoteOnly)
        #expect(!filters.isEmpty)
        #expect(filters.matches(query))

        filters.sources = ["com.apple.Safari"]
        filters.showHiddenNSFW = true
        filters.showsCustomDateRange = true
        #expect(filters.matches(query))

        filters.remoteOnly = false
        #expect(!filters.matches(query))

        filters.clear()
        #expect(filters == ShelfSearchFilters())
        #expect(filters.isEmpty)
    }

    @Test("Show Hidden widens the results, so only the narrowing chips count for ⌘A in an empty search")
    func whenOnlyHiddenIsOn_thenNothingIsNarrowed() {
        var filters = ShelfSearchFilters()
        #expect(!filters.narrowsResults)
        filters.showHiddenNSFW = true
        #expect(!filters.narrowsResults)
        for narrowed in [
            ShelfSearchFilters(types: ["text"]), ShelfSearchFilters(date: .today),
            ShelfSearchFilters(sources: ["a"]), ShelfSearchFilters(sensitiveOnly: true),
            ShelfSearchFilters(remoteOnly: true)
        ] {
            #expect(narrowed.narrowsResults)
        }
    }
}
