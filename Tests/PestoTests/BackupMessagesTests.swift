// SPDX-License-Identifier: MIT
import Testing
@testable import Pesto

@Suite("What the backup status says")
struct BackupMessagesTests {
    @Test("it promises a backup by itself only when automatic backup is on")
    func whenWaiting_thenHonestAboutAutomatic() {
        #expect(BackupMessages.waiting(automatic: true).contains("updates by itself"))
        #expect(!BackupMessages.waiting(automatic: false).contains("by itself"))
        #expect(BackupMessages.waiting(automatic: false).contains("Back Up Now"))
    }

    @Test("after a failed delete it does not say the person kept the backup")
    func whenDeleteFailed_thenNotCalledKept() {
        #expect(!BackupMessages.paused(deleteFailed: true).contains("kept"))
        #expect(BackupMessages.paused(deleteFailed: false).contains("kept the backup"))
    }
}
