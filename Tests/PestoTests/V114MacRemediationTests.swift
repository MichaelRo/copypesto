// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import PestoCore
import SwiftUI
import Testing
@testable import Pesto

@Suite("v1.14.0 macOS remediations")
@MainActor
struct V114MacRemediationTests {
    @Test("A7: Ask Pesto sets inline feedback when no filters match and clears on match or cancel")
    func whenAskMatchesNoFilters_thenFeedbackIsShownAndCleared() {
        let state = AppState()
        state.searchText = "nonsense phrase"

        state.apply(AskPestoQuery(keywords: "nonsense phrase", types: [], range: .all))
        #expect(state.askFeedback != nil)

        state.apply(AskPestoQuery(keywords: "invoice", types: [.url], range: .today))
        #expect(state.askFeedback == nil)

        state.apply(AskPestoQuery(keywords: "other", types: [], range: .all))
        #expect(state.askFeedback != nil)
        state.cancelAsk()
        #expect(state.askFeedback == nil)
    }

    @Test("A8: Move to Collection menu titles truncate over 38 characters and strip bidi overrides")
    func whenCollectionNameIsLongOrHasBidi_thenMenuTitleTruncatesAndSanitizes() {
        let longName = String(repeating: "A", count: 80)
        let truncated = ClipboardCard.menuCollectionTitle(longName)
        #expect(truncated.count == ClipboardCard.maxMenuCollectionTitleLength)
        #expect(truncated.hasSuffix("\u{2026}"))

        let spoofed = "Work\u{202E}txt.exe"
        let clean = ClipboardCard.menuCollectionTitle(spoofed)
        #expect(!clean.contains("\u{202E}"))
        #expect(clean == "Worktxt.exe")
    }

    @Test("A9: Quick Look preview level sits strictly above Clip Window (.floating + 1)")
    func whenClipWindowIsVisible_thenQuickLookPreviewLevelIsHigher() {
        let clipLevel = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        let qlLevel = QuickLookPreviewController.previewLevel(
            hostLevel: .floating,
            visibleWindowLevels: [.floating, clipLevel]
        )
        #expect(qlLevel.rawValue > clipLevel.rawValue)
    }

    @Test("Adv UX #6: Floating Window yields to Settings, About, Welcome, and sheets attached to them")
    func whenSettingsAboutOrWelcomeIsKey_thenFloatingWindowYields() {
        #expect(PinnedWindowController.shouldYield(toKeyWindowIdentifier: AccessibilityID.settingsWindow))
        #expect(PinnedWindowController.shouldYield(toKeyWindowIdentifier: AccessibilityID.aboutWindow))
        #expect(PinnedWindowController.shouldYield(toKeyWindowIdentifier: AccessibilityID.onboardingWindow))
        #expect(
            PinnedWindowController.shouldYield(
                toKeyWindowIdentifier: nil,
                sheetParentIdentifier: AccessibilityID.settingsWindow
            )
        )
        #expect(
            PinnedWindowController.shouldYield(
                toKeyWindowIdentifier: AccessibilityID.overlayPanel,
                sheetParentIdentifier: AccessibilityID.onboardingWindow
            )
        )
        #expect(!PinnedWindowController.shouldYield(toKeyWindowIdentifier: AccessibilityID.overlayPanel))
        #expect(!PinnedWindowController.shouldYield(toKeyWindowIdentifier: nil))
    }

    @Test("A10: next stored clip or shelf hide clears refusal banner without dropping off-shelf notices")
    func whenClipStoredOrShelfCloses_thenUserErrorClears() {
        let state = AppState()
        state.showUserMessage("Too large")
        #expect(state.lastUserError == "Too large")

        // Closing while already closed keeps an off-shelf refusal visible for the next open.
        state.isOverlayVisible = false
        #expect(state.lastUserError == "Too large")

        // Next successful copy clears the stale refusal.
        state.clipWasStored()
        #expect(state.lastUserError == nil)

        // Closing after the shelf was visible clears the banner immediately.
        state.isOverlayVisible = true
        state.showUserMessage("Too large")
        #expect(state.lastUserError == "Too large")
        state.isOverlayVisible = false
        #expect(state.lastUserError == nil)
    }

    @Test("Brain #2 & #3: About window is compact and Dockerfile maps to proper label")
    func whenCheckingAboutAndLanguageLabels_thenValuesMatchV114() {
        #expect(AboutView.windowSize == CGSize(width: 360, height: 492))
        #expect(CardSpecimenPalette.languageLabel("dockerfile") == "Dockerfile")
        #expect(CardSpecimenPalette.languageLabel("toml") == "TOML")
        #expect(CardSpecimenPalette.languageLabel("xml") == "XML")
    }
}
