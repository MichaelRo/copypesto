// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI
import XCTest
@testable import Pesto

/// Verifies `FillInPromptPanel` stays non-activating (`docs/testing.md` line 285): it can take keystrokes without
/// stealing Dock/menu-bar focus from the target app, and borderless panels measure via `NSHostingController` and clip
/// their backing layer corners for macOS 15/26 parity (B1, B9, B52).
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

    func test_whenFillInPromptMeasured_thenMultiFieldPromptIsTallerThanSingleField() {
        let oneField = FillInPromptModel(
            title: "Greeting",
            fields: [SnippetField(label: "Name", kind: .text(multiline: false), defaultValue: nil)],
            fills: SnippetFills()
        )
        let fourFields = FillInPromptModel(
            title: "Greeting",
            fields: [
                SnippetField(label: "Name", kind: .text(multiline: false), defaultValue: nil),
                SnippetField(label: "Company", kind: .text(multiline: false), defaultValue: nil),
                SnippetField(label: "Notes", kind: .text(multiline: true), defaultValue: nil),
                SnippetField(label: "Include footer", kind: .optional, defaultValue: nil)
            ],
            fills: SnippetFills()
        )

        let small = SafeHostingView.measuredSize(
            pesto: FillInPromptView(model: oneField), in: CGSize(width: 340, height: 640)
        )
        let tall = SafeHostingView.measuredSize(
            pesto: FillInPromptView(model: fourFields), in: CGSize(width: 340, height: 640)
        )

        XCTAssertGreaterThan(small.height, 100)
        XCTAssertGreaterThan(tall.height, small.height + 80)
        XCTAssertGreaterThanOrEqual(small.width, 339)
    }

    func test_whenLongToastMeasured_thenWidthFitsFullMessage() {
        let shortSize = ToastWindowController.measuredSize(for: .upToDate, widest: 750)
        let longSize = ToastWindowController.measuredSize(for: .filesGone, widest: 750)

        XCTAssertGreaterThanOrEqual(shortSize.width, 220)
        XCTAssertGreaterThan(longSize.width, 300)
        XCTAssertGreaterThanOrEqual(longSize.height, 44)
    }

    func test_whenClipRoundedCornersApplied_thenLayerHasContinuousMask() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 60))
        SafeHostingView.clipRoundedCorners(view, radius: 14)

        XCTAssertTrue(view.wantsLayer)
        XCTAssertEqual(view.layer?.cornerRadius, 14)
        XCTAssertEqual(view.layer?.cornerCurve, .continuous)
        XCTAssertEqual(view.layer?.masksToBounds, true)
    }
}
