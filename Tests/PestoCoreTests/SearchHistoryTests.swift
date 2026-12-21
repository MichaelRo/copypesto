// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("Search history")
struct SearchHistoryTests {
    @Test("nothing stored means no entries")
    func whenEmpty_thenNoEntries() {
        #expect(SearchHistory.recording("", in: []).isEmpty)
    }

    @Test("a new search goes to the front")
    func whenRecorded_thenMostRecentFirst() {
        var entries: [String] = []
        for query in ["one", "two", "three"] {
            entries = SearchHistory.recording(query, in: entries)
        }
        #expect(entries == ["three", "two", "one"])
    }

    @Test("repeating a search moves it to the front instead of duplicating it")
    func whenRepeated_thenMovedToFront() {
        var entries: [String] = []
        for query in ["one", "two", "one"] {
            entries = SearchHistory.recording(query, in: entries)
        }
        #expect(entries == ["one", "two"])
    }

    @Test("blank searches are not recorded, and spaces around a search are trimmed")
    func whenBlankOrPadded_thenHandled() {
        #expect(SearchHistory.recording("   ", in: ["a"]) == ["a"])
        #expect(SearchHistory.recording("", in: ["a"]) == ["a"])
        #expect(SearchHistory.recording("  padded  ", in: []) == ["padded"])
    }

    @Test("only the ten most recent searches are kept")
    func whenMoreThanTen_thenOldestDropped() {
        var entries: [String] = []
        for number in 1...12 {
            entries = SearchHistory.recording("q\(number)", in: entries)
        }
        #expect(entries.count == 10)
        #expect(entries.first == "q12" && entries.last == "q3")
    }

    @Test("a search containing the old storage separator stays one entry, as typed")
    func whenSeparatorInQuery_thenStaysOneEntry() {
        #expect(SearchHistory.recording("a|||b", in: []) == ["a|||b"])
    }

    @Test("a query that is itself a secret is not kept in the recent searches")
    func whenTheQueryIsASecret_thenItIsNotRecorded() {
        #expect(SearchHistory.recording("4242 4242 4242 4242", in: ["invoice"]) == ["invoice"])
        #expect(SearchHistory.recording("sk-ant-api03-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", in: []).isEmpty)
        #expect(SearchHistory.recording("quarterly report", in: ["invoice"]) == ["quarterly report", "invoice"])
    }
}
