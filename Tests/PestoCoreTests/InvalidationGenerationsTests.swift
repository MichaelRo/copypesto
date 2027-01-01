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
        #expect(generations.shouldRetryAfterGlobalClear(of: bystander, since: token))
    }

    @Test("the clip that changed never has its old picture loaded again, whether it fills the list or came before")
    func whenTheClipItselfChanged_thenItNeverRetries() {
        var generations = InvalidationGenerations()
        let (early, last) = (UUID(), UUID())
        let (earlyToken, lastToken) = (generations.token(for: early), generations.token(for: last))
        generations.invalidate(id: early)
        for _ in 1..<1024 {
            generations.invalidate(id: UUID())
        }
        generations.invalidate(id: last)
        #expect(!generations.shouldRetryAfterGlobalClear(of: early, since: earlyToken))
        #expect(!generations.shouldRetryAfterGlobalClear(of: last, since: lastToken))
    }

    @Test("a clip that changed before its picture began to load may still retry")
    func whenItChangedBeforeTheLoad_thenItMayRetry() {
        var generations = InvalidationGenerations()
        let id = UUID()
        generations.invalidate(id: id)
        let token = generations.token(for: id)
        for _ in 0..<1024 {
            generations.invalidate(id: UUID())
        }
        #expect(generations.shouldRetryAfterGlobalClear(of: id, since: token))
    }

    @Test("a lock or a full clear never lets work that began before it run again")
    func whenEverythingIsPurged_thenNothingRetries() {
        var generations = InvalidationGenerations()
        let id = UUID()
        let token = generations.token(for: id)
        for _ in 0...1024 {
            generations.invalidate(id: UUID())
        }
        generations.invalidateAll()
        #expect(!generations.shouldRetryAfterGlobalClear(of: id, since: token))
    }
}
