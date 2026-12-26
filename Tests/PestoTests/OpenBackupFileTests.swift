// SPDX-License-Identifier: MIT
import AppKit
import Testing
@testable import Pesto

@Suite("A backup opened from Finder")
@MainActor
struct OpenBackupFileTests {
    @Test("waits for the end of launch, and the last of several files wins")
    func whenOpenedDuringLaunch_thenItWaits() {
        let delegate = AppDelegate()
        let first = URL(fileURLWithPath: "/tmp/First.pestobackup")
        let last = URL(fileURLWithPath: "/tmp/Last.pestobackup")

        delegate.application(NSApp, open: [first, last])

        #expect(delegate.appState.pendingRestoreFile == last)
        #expect(delegate.appState.pendingSettingsSection == nil, "nothing opens before launch is over")
    }

    @Test("a link is not taken for a backup")
    func whenALinkIsOpened_thenNoRestoreIsOffered() throws {
        let delegate = AppDelegate()

        try delegate.application(NSApp, open: [#require(URL(string: "pesto://open"))])

        #expect(delegate.appState.pendingRestoreFile == nil)
    }
}
