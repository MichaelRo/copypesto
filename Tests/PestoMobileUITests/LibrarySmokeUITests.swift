// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// One pass through the library page per idiom, on a seeded, isolated launch (`-UITestMode`: its own store,
/// preferences and pasteboard): the cards are there, a tap copies, a search filters the same grid, the detail opens,
/// and on iPad the sidebar, a collection and the inspector work.
@MainActor
final class LibrarySmokeUITests: MobileUITestCase {
    func test_onIPhone_theLibraryCopiesSearchesAndOpensDetail() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pass")
        let app = launch(environment: Self.copiesOnTap)
        waitForSeededClips(in: app)
        XCTAssertTrue(element(MobileAccessibilityID.chipRow, in: app).exists, "the chip row sits under the bar")
        XCTAssertTrue(app.buttons["Trip"].waitForExistence(timeout: timeout), "the seeded collection has a chip")
        capture("iphone-library")
        capture("iphone-toolbar-light", app.navigationBars.firstMatch.screenshot())
        let secret = card(containing: "ghp_", in: app)
        if secret.exists { capture("iphone-secret-card", secret.screenshot()) }

        card(containing: "Packing list", in: app).tap()
        XCTAssertTrue(element(MobileAccessibilityID.noticeBanner, in: app).waitForExistence(timeout: timeout))
        capture("iphone-copied")

        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        field.typeText("Packing")
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))
        XCTAssertFalse(visibleCard(containing: "3F7D4E", in: app), "the search leaves out what does not match")
        XCTAssertTrue(app.buttons["Links"].exists, "a search offers the kinds")
        XCTAssertGreaterThan(app.buttons["Links"].frame.minY, app.buttons["Trip"].frame.midY)
        capture("iphone-search")
        app.dismissLibrarySearch()

        app.buttons["Pinned"].tap()
        XCTAssertTrue(card(containing: "Gate B7", in: app).waitForExistence(timeout: timeout), "Pinned shows the pin")
        XCTAssertFalse(visibleCard(containing: "Packing list", in: app), "Pinned leaves the rest out")
        openDetail(of: card(containing: "Gate B7", in: app), in: app)
        XCTAssertTrue(element(MobileAccessibilityID.copyButton, in: app).exists, "the detail offers Copy")
        capture("iphone-detail")
    }

    func test_whenCardIsDroppedOnCollectionChip_thenItJoinsTheCollection() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone chip row")
        let app = launch()
        waitForSeededClips(in: app)
        let clips = element(MobileAccessibilityID.chipRow, in: app)
        let trip = clips.buttons["Trip"]
        XCTAssertTrue(trip.waitForExistence(timeout: timeout))

        let moving = card(containing: "3F7D4E", in: app)
        XCTAssertTrue(moving.isHittable)
        moving.press(forDuration: 0.55, thenDragTo: trip)
        trip.tap()
        XCTAssertTrue(moving.waitForExistence(timeout: timeout))
    }

    func test_whenAClipIsHeldAtTheChipRowEdge_thenOffscreenCollectionsScrollIntoView() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone chip row")
        let app = launch(environment: ["PESTO_UITEST_SCROLL_COLLECTIONS": "1"])
        waitForSeededClips(in: app)
        let row = element(MobileAccessibilityID.chipRow, in: app)
        let lateChips = (5...10).map { row.buttons["Collection \($0)"] }
        XCTAssertFalse(lateChips.contains { row.frame.intersection($0.frame).width > 20 })

        let moving = card(containing: "3F7D4E", in: app)
        XCTAssertTrue(moving.isHittable)
        let edge = row.coordinate(withNormalizedOffset: CGVector(dx: 0.975, dy: 0.5))
        moving.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.55, thenDragTo: edge, withVelocity: .default, thenHoldForDuration: 1.1)
        XCTAssertTrue(lateChips.contains { row.frame.intersection($0.frame).width > 20 })
    }

    func test_whenPinnedChipIsTappedAgain_thenAllClipsReturn() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone chip row")
        let app = launch()
        waitForSeededClips(in: app)

        let chips = element(MobileAccessibilityID.chipRow, in: app)
        let pinned = chips.buttons["Pinned"]
        let all = chips.buttons["All"]
        pinned.tap()
        XCTAssertTrue(pinned.isSelected)
        pinned.tap()
        XCTAssertTrue(all.isSelected)
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))
    }

    func test_whenACardIsDraggedBeforeAnother_thenManualCollectionOrderChanges() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone collection grid")
        let app = launch(environment: ["PESTO_UITEST_REORDER_COLLECTION": "1"])
        waitForSeededClips(in: app)
        app.buttons["Trip"].tap()

        let gate = card(containing: "Gate B7", in: app)
        let link = card(containing: "copypesto.net", in: app)
        XCTAssertTrue(link.waitForExistence(timeout: timeout))
        XCTAssertTrue(gate.waitForExistence(timeout: timeout))
        XCTAssertLessThan(gate.frame.midX, link.frame.midX)
        let beforeGate = gate.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.5))
        link.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.55, thenDragTo: beforeGate)
        let before = NSPredicate { _, _ in link.frame.midX < gate.frame.midX }
        expectation(for: before, evaluatedWith: nil)
        waitForExpectations(timeout: timeout)
    }

    func test_onIPhone_darkAndLargeTextReadAsPesto() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pass")
        let dark = launch(environment: ["PESTO_UITEST_DEFAULT_appearanceMode": "dark"])
        waitForSeededClips(in: dark)
        capture("iphone-library-dark")
        capture("iphone-toolbar-dark", dark.navigationBars.firstMatch.screenshot())
        dark.terminate()

        let large = launch(arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        waitForSeededClips(in: large, atLeast: 1)
        let first = cards(in: large).firstMatch
        XCTAssertGreaterThan(first.frame.width, large.windows.firstMatch.frame.width * 0.8, "one card to a row")
        capture("iphone-large-text")
    }

    func test_onIPad_theSidebarCollectionAndInspectorWork() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the iPad pass")
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launch()
        waitForSeededClips(in: app)
        let sidebar = element(MobileAccessibilityID.sidebar, in: app)
        XCTAssertTrue(sidebar.waitForExistence(timeout: timeout))
        XCTAssertFalse(element(MobileAccessibilityID.chipRow, in: app).exists, "the sidebar stands in for the chips")
        capture("ipad-library")

        sidebar.staticTexts["Trip"].tap()
        XCTAssertTrue(card(containing: "copypesto.net", in: app).waitForExistence(timeout: timeout))
        XCTAssertFalse(visibleCard(containing: "Packing list", in: app), "the collection shows only its clips")

        openDetail(of: card(containing: "copypesto.net", in: app), in: app)
        XCTAssertTrue(sidebar.exists, "the inspector opens beside the sidebar")
        capture("ipad-inspector")

        app.buttons["Hide Sidebar"].firstMatch.tap()
        XCTAssertTrue(element(MobileAccessibilityID.chipRow, in: app).waitForExistence(timeout: timeout))
        capture("ipad-sidebar-hidden")
    }

    func test_onIPad_searchPlacesFiltersInTheLibraryWhenSidebarIsVisible() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the iPad pass")
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launch()
        waitForSeededClips(in: app)
        let sidebar = element(MobileAccessibilityID.sidebar, in: app)
        XCTAssertTrue(sidebar.waitForExistence(timeout: timeout))
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        field.typeText("Packing")

        let strip = element(MobileAccessibilityID.chipRow, in: app)
        let links = strip.buttons["Links"].firstMatch
        XCTAssertTrue(links.waitForExistence(timeout: timeout))
        XCTAssertFalse(strip.buttons["Trip"].exists, "collection controls stay in the sidebar")
        XCTAssertGreaterThan(links.frame.midY, field.frame.midY, "filters appear below search in the library")
        XCTAssertTrue(sidebar.staticTexts["Trip"].exists, "the sidebar keeps its collection")
        capture("ipad-search-with-sidebar")
    }

    func test_onIPad_searchPlacesFiltersBelowScopesWhenSidebarIsHidden() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the iPad pass")
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launch()
        waitForSeededClips(in: app)
        let hideSidebar = app.buttons["Hide Sidebar"].firstMatch
        XCTAssertTrue(hideSidebar.waitForExistence(timeout: timeout))
        hideSidebar.tap()

        let strip = element(MobileAccessibilityID.chipRow, in: app)
        let trip = strip.buttons["Trip"].firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: timeout))
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        field.typeText("Packing")

        let links = strip.buttons["Links"].firstMatch
        XCTAssertTrue(links.waitForExistence(timeout: timeout))
        XCTAssertGreaterThan(links.frame.minY, trip.frame.midY)
        capture("ipad-search-with-sidebar-hidden")
    }
}
