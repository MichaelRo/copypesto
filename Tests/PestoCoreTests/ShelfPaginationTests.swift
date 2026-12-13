// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("Shelf pagination keeps displayLimit and focus aligned")
struct ShelfPaginationTests {
    @Test("constants match the shelf page size and increment")
    func whenChecked_thenDefaultsMatch() {
        #expect(ShelfPagination.initialLimit == 60)
        #expect(ShelfPagination.pageIncrement == 200)
    }

    @Test("limitToInclude keeps the current limit for visible indices and steps by 200 past it")
    func whenIndexExceedsCurrentLimit_thenExpandsInPageIncrements() {
        #expect(ShelfPagination.limitToInclude(index: -1, currentLimit: 60) == 60)
        #expect(ShelfPagination.limitToInclude(index: 0, currentLimit: 60) == 60)
        #expect(ShelfPagination.limitToInclude(index: 59, currentLimit: 60) == 60)
        #expect(ShelfPagination.limitToInclude(index: 60, currentLimit: 60) == 260)
        #expect(ShelfPagination.limitToInclude(index: 259, currentLimit: 60) == 260)
        #expect(ShelfPagination.limitToInclude(index: 260, currentLimit: 60) == 460)
        #expect(ShelfPagination.limitToInclude(index: 100, currentLimit: 260) == 260)
    }

    @Test("nextLimit advances only when more clips remain beyond displayLimit")
    func whenMoreClipsRemain_thenNextLimitAdvancesByIncrement() {
        #expect(ShelfPagination.nextLimit(after: 60, total: 60) == 60)
        #expect(ShelfPagination.nextLimit(after: 60, total: 61) == 260)
        #expect(ShelfPagination.nextLimit(after: 260, total: 500) == 460)
    }
}
