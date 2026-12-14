// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import XCTest
@testable import Pesto

/// Verifies `FillInPromptPanel` stays non-activating (`docs/testing.md` line 285): it can take keystrokes without
/// stealing Dock/menu-bar focus from the target app.
@MainActor
final class FillInPromptPanelTests: XCTestCase {
    func test_whenFillInPromptPanelCreated_thenItIsNonActivatingKeyablePanel() {
        let panel = FillInPromptPanel()
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertFalse(panel.becomesKeyOnlyIfNeeded)
    }
}
