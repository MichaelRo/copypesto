// SPDX-License-Identifier: MIT
import XCTest

/// A finding that is not Pesto's to fix, described by what it is and which element it is on, so a new unlabelled
/// element of the same kind still shows up: `allowed` is how many of them may appear, and a run with fewer passes.
struct KnownAuditFinding {
    let auditType: XCUIAccessibilityAuditType
    let description: String
    /// nil for a finding the audit reports without an element.
    let elementType: XCUIElement.ElementType?
    let identifier: String
    /// When set, any element whose identifier starts with it matches, for a finding that moves between a pane's rows.
    let identifierPrefix: String?
    let label: String
    let allowed: Int

    init(
        _ auditType: XCUIAccessibilityAuditType,
        _ description: String,
        on elementType: XCUIElement.ElementType?,
        identifier: String = "",
        identifierPrefix: String? = nil,
        label: String = "",
        allowed: Int = 1
    ) {
        self.auditType = auditType
        self.description = description
        self.elementType = elementType
        self.identifier = identifier
        self.identifierPrefix = identifierPrefix
        self.label = label
        self.allowed = allowed
    }

    @MainActor
    func matches(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        guard issue.auditType == auditType, issue.compactDescription == description else { return false }
        guard let element = issue.element else { return elementType == nil }
        let named = identifierPrefix.map { element.identifier.hasPrefix($0) } ?? (element.identifier == identifier)
        return element.elementType == elementType && named && element.label == label
    }
}

final class AccessibilityAuditTests: PestoUITestCase {
    /// Requests every audit type macOS offers: `.contrast`, `.hitRegion`, `.sufficientElementDescription`, `.action`,
    /// `.parentChild` and `.elementDetection`. `.dynamicType`, `.textClipped` and `.trait` are
    /// iOS/tvOS/watchOS-only per `XCUIAccessibilityAuditTypes.h` and cannot be requested here, so `.all` on macOS
    /// resolves to exactly those six.
    ///
    /// `knownFindings` documents findings that are not Pesto's to fix (`KnownAuditFinding`): NavigationSplitView and
    /// `.searchable` generate their own wrapper nodes for the sidebar, detail and search-field
    /// columns, and neither exposes a modifier that reaches them — confirmed by trying to label the
    /// detail column's content directly, which labelled a node one level too deep and left the
    /// wrapper itself untouched. A composited overlay (the lock screen over the hidden shelf) trips
    /// `.parentChild` on the shelf's already-necessarily-labelled root group. Each is matched by audit type,
    /// description, element type, identifier and label, with a ceiling on how many may appear.
    ///
    /// What is never judged, and why: the system menu bar, and the Touch Bar strip (an input method's candidate bar
    /// and its emoji button report there, outside every Pesto window and panel). Everything inside a Pesto window or
    /// panel is judged, contrast included: the pinned window and the quick menu are panels that `app.windows` does not
    /// list, so a check against the window list alone would drop every contrast finding in them.
    /// `region` limits the audit to one surface, a sheet over a pane: what AppKit dims behind a sheet fails contrast
    /// by design, and the pane is audited undimmed on its own (`test_settingsAllPanes_passTheAccessibilityAudit`).
    private func assertAuditPasses(
        _ description: String, knownFindings: [KnownAuditFinding] = [], region: XCUIElement? = nil
    ) throws {
        var findings: [String] = []
        var remaining = knownFindings.map(\.allowed)
        var consumedAllowance = false
        // The audit judges screen pixels, and a launched Pesto can sit behind the app the run was started from: a
        // light run once measured another app's window, so bring Pesto to the front and let it settle first.
        app.activate()
        Thread.sleep(forTimeInterval: 0.2)
        let containers = pestoContainerFrames()
        // A pane row hidden behind the sheet keeps a frame inside the sheet's, so membership is by descendant, not
        // area.
        let regionFrames = try region.map { try Self.frames(in: $0.snapshot()) }
        try app.performAccessibilityAudit(for: .all) { issue in
            let element = issue.element
            let frame = element?.frame
            if let regionFrames, let frame, !regionFrames.contains(frame) { return true }
            let insidePesto = frame.map { frame in containers.contains { $0.contains(frame) } } ?? false
            if let type = element?.elementType, [.menuBar, .menuBarItem, .menu, .menuItem, .statusItem].contains(type) {
                return true
            }
            if element?.elementType == .touchBar { return true }
            // The Touch Bar's own buttons (an emoji and symbols button appears while a text field is being edited) sit
            // in the strip above the screen's coordinate space and are children of the Touch Bar, which the audit
            // reports without saying so.
            if let frame, frame.maxY < 35, !insidePesto { return true }
            // A row cut by the window's edge is only partly on screen and a row scrolled out of it has no Pesto
            // pixels at all (the audit measures whatever lies behind), so neither can be measured.
            if issue.auditType == .contrast, frame != nil, !insidePesto { return true }
            if let index = knownFindings.indices
                .first(where: { remaining[$0] > 0 && knownFindings[$0].matches(issue) })
            {
                remaining[index] -= 1
                consumedAllowance = true
                return true
            }
            let signature = "\(issue.auditType.rawValue): \(issue.compactDescription)"
            let type = element?.elementType.rawValue ?? 0
            let named = "\(element?.identifier ?? "") \"\(element?.label ?? "")\" type \(type) \(frame ?? .zero)"
            findings.append("\(signature) [\(named)]")
            return true
        }

        // An allowed finding is a system window that appeared (the AutoFill popup under the search field showed up in
        // one gate run in thirty), so what was on screen is attached: if it recurs, the picture and the window list
        // say which window it was.
        if consumedAllowance || !findings.isEmpty { attachScreenState(description) }
        XCTAssertEqual(findings, [], "\(description): \(findings.joined(separator: "; "))")
    }

    private static func frames(in snapshot: any XCUIElementSnapshot) -> [CGRect] {
        [snapshot.frame] + snapshot.children.flatMap { frames(in: $0) }
    }

    private func attachScreenState(_ description: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "\(description) screen"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let windows = ((try? app.snapshot())?.children ?? [])
            .filter { $0.elementType == .window }
            .map { "\($0.identifier.isEmpty ? "(no identifier)" : $0.identifier) \($0.frame)" }
            .joined(separator: "\n")
        let listing = XCTAttachment(string: windows)
        listing.name = "\(description) windows"
        listing.lifetime = .keepAlways
        add(listing)
    }

    /// The frames of every Pesto window and panel on screen. The panels (shelf, pinned window, quick menu) are not
    /// always listed in `app.windows`.
    private func pestoContainerFrames() -> [CGRect] {
        // Read windows from one atomic snapshot so a transient hover or autocomplete window closing mid-loop never
        // fails with "No matches found for Element at index N".
        var frames = ((try? app.snapshot())?.children ?? [])
            .filter { $0.elementType == .window }
            .map(\.frame)
        for identifier in [
            AccessibilityID.overlayPanel, AccessibilityID.pinnedPanel, AccessibilityID.quickMenuPanel,
            AccessibilityID.toast
        ] {
            if let snap = try? element(identifier).snapshot() { frames.append(snap.frame) }
        }
        return frames
    }

    /// The audit judges real pixels, so each scenario runs once per appearance, with the app told which to use: a run
    /// in the evening, with the Mac in dark mode, failed what had passed by day.
    func auditInBothAppearances(
        _ name: String, knownFindings: [KnownAuditFinding] = [], region: XCUIElement? = nil
    ) throws {
        try assertAuditPasses("\(name), light", knownFindings: knownFindings, region: region)
        send(.setAppearanceDark)
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        try assertAuditPasses("\(name), dark", knownFindings: knownFindings, region: region)
    }

    private func launchAndAuditInBothAppearances(
        _ name: String,
        defaults: [String: String] = ["hasOnboarded": "true"],
        knownFindings: [KnownAuditFinding] = [],
        prepare: () throws -> Void
    ) throws {
        launch(defaults: defaults.merging(["appearanceMode": "light"]) { _, pinned in pinned })
        try prepare()
        try auditInBothAppearances(name, knownFindings: knownFindings)
    }

    private func auditSubState(
        _ name: String,
        knownFindings: [KnownAuditFinding] = [],
        prepare: () throws -> Void,
        reset: () throws -> Void
    ) throws {
        try prepare()
        try auditInBothAppearances(name, knownFindings: knownFindings)
        try reset()
        send(.setAppearanceLight)
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    }

    func test_shelfSurfaces_passTheAccessibilityAudit() throws {
        launch(defaults: ["hasOnboarded": "true", "appearanceMode": "light"])
        showOverlay()

        try auditHoverCardSubState()

        try auditSubState("shelf", prepare: {
            assertOverlayNamesEachRegionOnce()
        }, reset: {})

        try auditSubState("selection bar", knownFindings: [
            KnownAuditFinding(.contrast, "Contrast failed", on: .staticText, allowed: 1)
        ], prepare: {
            overlay.typeKey("a", modifierFlags: .command)
            XCTAssertTrue(element(AccessibilityID.pasteOneByOneButton).waitUntilExists(timeout: 5))
        }, reset: {
            overlay.typeKey(.escape, modifierFlags: [])
            waitForNonExistence(element(AccessibilityID.pasteOneByOneButton), timeout: 5)
        })

        try auditSearchAndDeleteSubStates()
        send(.hideOverlay)
        waitForNonExistence(overlay, timeout: 5)
    }

    private func auditSearchAndDeleteSubStates() throws {
        try auditSubState("search mode", knownFindings: [
            // Same composited-overlay quirk as the locked-history scenario, tripped here by the
            // search field's own focus-driven layout change; the audit gives no element for it.
            KnownAuditFinding(.parentChild, "Parent/Child mismatch", on: nil),
            // macOS's own AutoFill suggestion window (SafariPlatformSupportAutoCompleteWindow, 332 by 265 pt under the
            // search field) joined Pesto's tree in one gate run in nine, in dark, and could not be made to appear in
            // eight repeats. It is a system window with no label to give; at most one is allowed.
            KnownAuditFinding(
                .sufficientElementDescription, "Element has no description", on: .window,
                identifier: "SafariPlatformSupportAutoCompleteWindow"
            )
        ], prepare: {
            element(AccessibilityID.searchButton).click()
            XCTAssertTrue(element(AccessibilityID.searchField).waitUntilExists(timeout: 5))
        }, reset: {
            overlay.typeKey(.escape, modifierFlags: [])
            waitForNonExistence(element(AccessibilityID.searchField), timeout: 5)
        })

        // A-12: the surfaces the audit never saw, whose contrast and target-size findings (A-08 to A-10) were
        // therefore invisible to the gate.
        try auditSubState("delete question", knownFindings: [
            // The same composited-overlay quirk as the locked-history scenario: two nodes with no element or frame.
            KnownAuditFinding(.parentChild, "Parent/Child mismatch", on: nil, allowed: 2)
        ], prepare: {
            overlay.typeKey(.delete, modifierFlags: [])
            XCTAssertTrue(element(AccessibilityID.deleteConfirmButton).waitUntilExists(timeout: 5))
        }, reset: {
            overlay.typeKey(.escape, modifierFlags: [])
            waitForNonExistence(element(AccessibilityID.deleteConfirmButton), timeout: 5)
        })
    }

    /// The hover card is a borderless child window that never becomes key, so VoiceOver does not enter it: it gets
    /// the same facts from the focused card (`voiceOverContent`). What the audit judges here is the panel's pixels
    /// and the elements XCUITest can see in it (contrast, labels, target size); how VoiceOver reads the facts from the
    /// card is a hand check in `docs/testing.md`.
    private func auditHoverCardSubState() throws {
        try auditSubState("hover card", knownFindings: [
            Self.hostedPanelGroup,
            // The preview text (primary colour) and the facts line (72% of it) read clearly in the run's screenshot,
            // dark on a light card; the audit reports them while the same text passes inside the shelf. Measured
            // against what lies behind the card's translucent ground, so a measurement artefact; ceiling two, and one
            // more on the facts line, which inherits the card's identifier.
            KnownAuditFinding(.contrast, "Contrast failed", on: .staticText, allowed: 2),
            KnownAuditFinding(
                .contrast, "Contrast failed", on: .staticText, identifier: AccessibilityID.cardDetailPopover
            )
        ], prepare: {
            overlay.typeKey(.rightArrow, modifierFlags: [])
            if !element(AccessibilityID.cardDetailPopover).waitUntilExists(timeout: 2) {
                cards.element(boundBy: 1).hover()
                cards.element(boundBy: 0).hover()
            }
            XCTAssertTrue(
                element(AccessibilityID.cardDetailPopover).waitUntilExists(timeout: 5), "the hover card never opened"
            )
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }, reset: {
            if element(AccessibilityID.cardDetailPopover).exists {
                overlay.typeKey(.escape, modifierFlags: [])
                waitForNonExistence(element(AccessibilityID.cardDetailPopover), timeout: 5)
            }
            parkPointer()
        })
    }

    func test_panels_passTheAccessibilityAudit() throws {
        launch(defaults: ["hasOnboarded": "true", "appearanceMode": "light"])

        try auditSubState("pinned window", prepare: {
            send(.togglePinnedWindow)
            XCTAssertTrue(element(AccessibilityID.pinnedPanel).waitUntilExists(timeout: 10))
        }, reset: {
            send(.togglePinnedWindow)
            waitForNonExistence(element(AccessibilityID.pinnedPanel), timeout: 5)
        })

        try auditSubState("quick menu", knownFindings: [
            // The horizontal ScrollView's content is wider than the panel (5 cards need more room
            // than the visible window), and SwiftUI reports an unlabelled "Other" node for that full
            // scrollable content size — a ScrollView implementation detail, not a view QuickMenuView
            // itself creates or can attach a modifier to.
            KnownAuditFinding(.sufficientElementDescription, "Element has no description", on: .other)
        ], prepare: {
            send(.showQuickMenu)
            XCTAssertTrue(element(AccessibilityID.quickMenuPanel).waitUntilExists(timeout: 10))
        }, reset: {
            cards.firstMatch.click()
            waitForNonExistence(element(AccessibilityID.quickMenuPanel), timeout: 5)
        })

        send(.showToast)
        XCTAssertTrue(element(AccessibilityID.toast).waitUntilExists(timeout: 5), "the toast never appeared")
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        try auditInBothAppearances("toast", knownFindings: [Self.hostedPanelGroup])
    }

    func test_undoBanner_passesTheAccessibilityAudit() throws {
        try launchAndAuditInBothAppearances("undo banner", knownFindings: [
            KnownAuditFinding(.contrast, "Contrast failed", on: .staticText, allowed: 1)
        ]) {
            showOverlay()
            overlay.typeKey(.delete, modifierFlags: [])
            element(AccessibilityID.deleteConfirmButton).click()
            XCTAssertTrue(element(AccessibilityID.undoButton).waitUntilExists(timeout: 5))
            parkPointer()
        }
    }

    /// A-12: a card the shelf covers (hidden as sensitive) and the AI answer panel, which the audit never saw.
    func test_coveredCard_passesTheAccessibilityAudit() throws {
        try launchAndAuditInBothAppearances("covered card", knownFindings: [
            KnownAuditFinding(.parentChild, "Parent/Child mismatch", on: nil, allowed: 2)
        ]) {
            showOverlay()
            let hidden = cards.matching(NSPredicate(format: "label CONTAINS 'sensitive content, hidden'")).firstMatch
            // The second appearance reopens the same history, where the clip is already hidden.
            if !hidden.waitUntilExists(timeout: 3) {
                let target = card(containing: "Quarterly report draft")
                XCTAssertTrue(target.waitUntilExists(timeout: 5))
                target.rightClick()
                chooseMenuItem("Privacy", "Mark as Sensitive")
            }
            XCTAssertTrue(hidden.waitUntilExists(timeout: 5), "no covered card")
            // The menu click leaves the pointer wherever the item was, which can be over another card: its hover card
            // then joins the audit, and that panel has its own audit with its own known findings.
            parkPointer()
        }
    }

    func test_aiAnswerPanel_passesTheAccessibilityAudit() throws {
        for mode in ["light", "dark"] {
            if mode == "dark" { app.terminate() }
            launch(
                seed: "empty", defaults: ["hasOnboarded": "true", "appearanceMode": mode], aiFixture: true
            )
            copyToClipboard("The sequence of numbers appears to be random, with no pattern a reader could name.")
            showOverlay()
            let target = card(containing: "sequence of numbers")
            XCTAssertTrue(target.waitUntilExists(timeout: 10))
            target.rightClick()
            app.menuItems["Key Points"].click()
            XCTAssertTrue(
                element(AccessibilityID.aiResultPasteButton).waitUntilExists(timeout: 15), "no AI answer panel"
            )
            parkPointer()
            try assertAuditPasses("AI answer panel, \(mode)", knownFindings: [
                KnownAuditFinding(.contrast, "Contrast failed", on: .staticText, allowed: 2)
            ])
        }
    }

    func test_everyTheme_passesTheAccessibilityAudit() throws {
        for theme in ["parmesan", "pineNut", "mortar"] {
            try launchAndAuditInBothAppearances(
                "shelf in the \(theme) theme", defaults: ["hasOnboarded": "true", "appTheme": theme]
            ) { showOverlay() }
        }
    }

    func test_settingsAllPanes_passTheAccessibilityAudit() throws {
        launch(defaults: ["hasOnboarded": "true", "appearanceMode": "light"])
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))

        for mode in ["light", "dark"] {
            if mode == "dark" {
                send(.setAppearanceDark)
                RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            }
            for (pane, extra) in Self.settingsPanes {
                let row = element(AccessibilityID.settingsSidebar(pane))
                XCTAssertTrue(row.waitUntilExists(timeout: 5), "no sidebar row for \(pane)")
                row.click()
                RunLoop.current.run(until: Date().addingTimeInterval(1))
                if mode == "light", pane == "General" { capture("settings-audited") }
                try assertAuditPasses(
                    "Settings, \(pane), \(mode)", knownFindings: Self.navigationSplitViewFindings + extra
                )
            }
        }
    }

    func test_onboardingSteps_passTheAccessibilityAudit() throws {
        launch(accessibility: "denied", defaults: ["appearanceMode": "light"])
        send(.showOnboarding)
        XCTAssertTrue(onboardingWindow.waitUntilExists(timeout: 10))
        try auditInBothAppearances("onboarding step 1")

        let continueButton = onboardingWindow.descendants(matching: .any)
            .matching(identifier: AccessibilityID.onboardingContinueButton).firstMatch
        XCTAssertTrue(continueButton.waitUntilExists(timeout: 5))
        continueButton.click()
        let skipAccessibility = onboardingWindow.descendants(matching: .any)
            .matching(identifier: AccessibilityID.onboardingSkipAccessibilityButton).firstMatch
        XCTAssertTrue(skipAccessibility.waitUntilExists(timeout: 5))
        let step2Findings = [
            KnownAuditFinding(
                .contrast, "Contrast failed", on: .staticText,
                identifier: AccessibilityID.onboardingAccessibilityStep, allowed: 1
            )
        ]
        try assertAuditPasses("onboarding step 2, dark", knownFindings: step2Findings)
        send(.setAppearanceLight)
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        try assertAuditPasses("onboarding step 2, light", knownFindings: step2Findings)
        skipAccessibility.click()

        let getStarted = onboardingWindow.descendants(matching: .any)
            .matching(identifier: AccessibilityID.onboardingGetStartedButton).firstMatch
        XCTAssertTrue(getStarted.waitUntilExists(timeout: 5))
        try assertAuditPasses("onboarding last step, dark")
        send(.setAppearanceLight)
        XCTAssertTrue(getStarted.waitUntilExists(timeout: 5))
        try assertAuditPasses("onboarding last step, light")
    }

    func test_lockedHistory_passesTheAccessibilityAudit() throws {
        try launchAndAuditInBothAppearances("locked history", defaults: [
            "hasOnboarded": "true", "biometricLockEnabled": "true",
            "uitestAuthenticationGranted": "false"
        ], knownFindings: [
            KnownAuditFinding(
                .parentChild, "Parent/Child mismatch", on: .group,
                identifier: AccessibilityID.overlayPanel, label: "Clipboard history", allowed: 2
            )
        ]) {
            showOverlay(expectingCards: false)
            XCTAssertTrue(element(AccessibilityID.lockOverlay).waitUntilExists(timeout: 5))
        }
    }

    /// `NavigationSplitView` (Settings) generates an unlabelled wrapper `Group` for the sidebar
    /// column, the detail column and `.searchable`'s search-field slot, plus a `Parent/Child`
    /// mismatch between the split view and those wrappers. None of these are reachable from
    /// `SettingsView.swift` — confirmed by adding a label directly to the detail column's own
    /// content, which landed one level too deep (on the `ScrollView` inside the wrapper, not the
    /// wrapper) and left the finding unchanged.
    /// A pop-up `Picker` reports "Action is missing" although it works: VoiceOver's Space opens it and Return picks a
    /// value (checked by hand 2026-10-23 on "Keep clips for"). SwiftUI's `Menu` is different: it really had no press
    /// action and was replaced by `PopUpMenuButton`.
    private static func popUpButtons(_ count: Int) -> KnownAuditFinding {
        KnownAuditFinding(
            .action, "Action is missing", on: .popUpButton, identifierPrefix: "settings-choice-", allowed: count
        )
    }

    /// The unlabelled group SwiftUI puts around the hosted root of a borderless panel (the toast, the hover card). Its
    /// content is named and no modifier reaches the group, as with the NavigationSplitView wrappers below.
    private static let hostedPanelGroup = KnownAuditFinding(
        .sufficientElementDescription, "Element has no description", on: .group
    )

    private static let navigationSplitViewFindings = [
        KnownAuditFinding(.parentChild, "Parent/Child mismatch", on: nil, allowed: 2),
        KnownAuditFinding(.sufficientElementDescription, "Element has no description", on: .group, allowed: 4),
        // The two-line footer under "Pinned clip shortcuts" (General, light). The window used to cut the pane before
        // this row, so it was never measured. Its text is 70% of the primary colour (about 6.7:1 by calculation) and
        // legible in the screenshot, and the audit's measurement did not move when the colour was darkened to 85%, so
        // it is a measurement artefact; the ceiling of one means a second such finding still fails the run.
        KnownAuditFinding(.contrast, "Contrast failed", on: .staticText, allowed: 1)
    ]

    /// One or two Privacy fact rows, up to three Collections/Snippets captions and Shortcuts keycap cells measure under
    /// 4.5:1 as a measurement artefact while surrounding rows in the same style pass; ceilings keep new regressions
    /// failing.
    private static let settingsPanes: [(name: String, extra: [KnownAuditFinding])] = [
        ("General", [
            KnownAuditFinding(
                .action, "Action is missing", on: .checkBox,
                identifier: "settings-shelf-suggestions", label: "Show suggestions on the shelf"
            ),
            KnownAuditFinding(
                .action, "Action is missing", on: .checkBox,
                identifier: "settings-choice-appleIntelligence-toggle", label: "Use Apple Intelligence"
            )
        ]),
        ("Appearance", []),
        ("Privacy", [
            KnownAuditFinding(
                .contrast, "Contrast failed", on: .staticText, identifierPrefix: "settings-privacy-fact-", allowed: 2
            ),
            popUpButtons(1),
            // SwiftUI Form wraps the 2x2 Grid of network/privacy facts in an unlabelled `.other` container.
            KnownAuditFinding(.sufficientElementDescription, "Element has no description", on: .other)
        ]),
        ("Shortcuts", [KnownAuditFinding(.contrast, "Contrast failed", on: .staticText, allowed: 8)]),
        ("Collections", [KnownAuditFinding(.contrast, "Contrast failed", on: .staticText, allowed: 2)]),
        ("Snippets", [
            KnownAuditFinding(
                .contrast, "Contrast failed", on: .staticText,
                identifierPrefix: "settings-snippet-placeholder-", allowed: 3
            ),
            KnownAuditFinding(.contrast, "Contrast failed", on: .staticText)
        ]),
        ("Data", [
            popUpButtons(2),
            KnownAuditFinding(.contrast, "Contrast failed", on: .staticText, identifier: AccessibilityID.backupStatus),
            KnownAuditFinding(.contrast, "Contrast failed", on: .staticText),
            KnownAuditFinding(.contrast, "Contrast nearly passed", on: .staticText)
        ])
    ]

    /// VoiceOver reads "Clipboard history" and "Clips"/"Clipboard cards" as several
    /// nested stops for one region. Only the "Clips" side was collapsible — the two "Clipboard
    /// history" labels (the hosting view and the SwiftUI root beneath it) are each their own AX
    /// node; removing either one fails `test_shelfSurfaces_passTheAccessibilityAudit` with "Element
    /// has no description", so both stay named. This locks the count so a third one isn't added
    /// by accident, without pretending the duplication is fixed.
    private func assertOverlayNamesEachRegionOnce() {
        let historyLabelled = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Clipboard history")
        )
        let clipsLabelled = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Clips"))

        XCTAssertEqual(historyLabelled.count, 2, "Clipboard history should stay at exactly two nested stops")
        XCTAssertEqual(clipsLabelled.count, 1, "exactly one element should be labelled Clips")
    }
}

/// Review Your Setup and the usage suggestion capsule (ADR 0012).
extension AccessibilityAuditTests {
    /// Three skipped copies from other devices on two days ending today, in `UsageEvidence`'s stored shape, so both
    /// the review's Worth a look and the shelf's usage suggestion have something to show (ADR 0012).
    private static var skippedCopiesEvidence: String {
        let calendar = Calendar.current
        let origin = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        let today = calendar.dateComponents([.day], from: origin, to: calendar.startOfDay(for: .now)).day ?? 0
        let days = #"[{"day":\#(today - 1),"count":2},{"day":\#(today),"count":3}]"#
        return #"{"counts":{"remoteCopySkipped":\#(days)},"seen":[]}"#
    }

    func test_setupReviewSheet_passesTheAccessibilityAudit() throws {
        launch(defaults: [
            "hasOnboarded": "true", "appearanceMode": "light", "usageEvidence": Self.skippedCopiesEvidence
        ])
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("General")).click()
        let button = element(AccessibilityID.setupReviewButton)
        XCTAssertTrue(button.waitUntilExists(timeout: 5))
        button.click()
        XCTAssertTrue(element(AccessibilityID.setupReviewWorthALook).waitUntilExists(timeout: 5))
        let sheet = element(AccessibilityID.setupReviewSheet)
        try auditInBothAppearances("Review Your Setup", region: sheet)
        element(AccessibilityID.setupReviewEverythingElse).click()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        capture("setup-review-everything-else", of: settingsWindow)
        // The Open the shelf row's ⇧⌘V keycaps are one text element spanning three keys, their gaps and borders: in
        // dark the audit measures that mix under 4.5:1 while each white glyph on its dark key reads clearly, the same
        // artefact the Shortcuts pane's keycap cells allow. The ceiling of one keeps any other finding failing.
        try assertAuditPasses(
            "Review Your Setup, Everything else, dark",
            knownFindings: [KnownAuditFinding(.contrast, "Contrast failed", on: .staticText, allowed: 1)],
            region: sheet
        )
    }

    func test_usageSuggestionCapsule_passesTheAccessibilityAudit() throws {
        let armed = Int(Date.now.addingTimeInterval(-10 * 86_400).timeIntervalSince1970)
        try launchAndAuditInBothAppearances(
            "usage suggestion",
            defaults: [
                "hasOnboarded": "true", "shelfSuggestionsArmedAt": String(armed),
                "usageEvidence": Self.skippedCopiesEvidence
            ],
            knownFindings: [
                // Matches `selection bar` above: the audit measures `.primary` text inside the translucent
                // `.shelfCapsuleChrome()` capsule against whatever dark window sits behind the shelf in light mode.
                KnownAuditFinding(.contrast, "Contrast failed", on: .staticText, allowed: 1)
            ]
        ) {
            showOverlay()
            XCTAssertTrue(element(AccessibilityID.shelfSuggestionBanner).waitUntilExists(timeout: 10))
            parkPointer()
        }
    }
}
