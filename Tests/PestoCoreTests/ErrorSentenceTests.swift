// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("What an error says to a person")
struct ErrorSentenceTests {
    private struct Spoken: LocalizedError {
        var errorDescription: String? {
            "The disk is full."
        }
    }

    @Test("a sentence the error or the system carries is shown, and a bare Swift error adds nothing")
    func whenJoined_thenNoRawErrorShows() {
        #expect(ErrorSentence.joined("Sync stopped.", Spoken()) == "Sync stopped. The disk is full.")
        #expect(ErrorSentence.readable(CocoaError(.fileWriteNoPermission)) != nil)
        #expect(ErrorSentence.joined("Sync stopped.", SyncError.wrongKey) == "Sync stopped.")
    }
}
