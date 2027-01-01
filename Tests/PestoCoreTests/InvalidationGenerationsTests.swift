// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Work that an invalidation overtakes")
struct InvalidationGenerationsTests {
    @Test("deleting more clips than are tracked lets another clip's picture load again")
    func whenTrackedItemsOverflow_thenOtherWorkMayRetry() {
        var generations = InvalidationGenerations()
        let bystander = UUID()
        let token = generations.token(for: bystander)
        for _ in 0...1024 {
            generations.invalidate(id: UUID())
        }
        #expect(generations.token(for: bystander) != token)
        #expect(generations.shouldRetryAfterGlobalClear(since: token))
    }

    @Test("a lock or a full clear never lets work that began before it run again")
    func whenEverythingIsPurged_thenNothingRetries() {
        var generations = InvalidationGenerations()
        let token = generations.token(for: UUID())
        for _ in 0...1024 {
            generations.invalidate(id: UUID())
        }
        generations.invalidateAll()
        #expect(!generations.shouldRetryAfterGlobalClear(since: token))
    }
}
