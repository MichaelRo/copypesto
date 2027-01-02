// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// Shared iOS UI-test harness with isolated session seeding and context-menu quiescence handling.
/// UIKit's `_UIContextMenuPresentation` keeps a `UIViewPropertyAnimator` live while a card menu is open, which causes
/// XCUITest's animation-idle wait to stall for 60 seconds on long-presses and menu taps unless
/// `idleAnimationWaitEnabled` is temporarily suspended for those context-menu interactions.
@MainActor
class MobileUITestCase: XCTestCase {
    /// A tap opens a clip unless the person chose Copy.
    static let copiesOnTap = ["PESTO_UITEST_DEFAULT_cardTapAction": "copy"]

    let timeout: TimeInterval = 15
    let session = "mobile-\(UUID().uuidString)"
    /// Fulfilled once the app has put every sample in place (`MobileSeed`), not only the first cards.
    private var seeding: XCTDarwinNotificationExpectation?

    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
    }

    func launch(
        environment: [String: String] = [:], arguments: [String] = [], seed: String = "basic"
    )
    -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMode", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + arguments
        app.launchEnvironment["PESTO_UITEST_SESSION"] = session
        app.launchEnvironment["PESTO_UITEST_SEED"] = seed
        if let iconsDir = ProcessInfo.processInfo.environment["PESTO_SOURCE_ICONS_DIR"] {
            app.launchEnvironment["PESTO_UITEST_SOURCE_ICONS_DIR"] = iconsDir
        }
        app.quietsInProcessLogging()
        for (key, value) in environment {
            app.launchEnvironment[key] = value
        }
        seeding = app.launchEnvironment["PESTO_UITEST_SEED"] == "basic"
            ? XCTDarwinNotificationExpectation(notificationName: "pesto.uitest.seeded.\(session)") : nil
        app.launch()
        return app
    }

    func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Opens Settings; on iPad, also the sidebar's row that holds what the test looks for.
    func openSettings(_ page: String, in app: XCUIApplication) {
        element(MobileAccessibilityID.settingsButton, in: app).tap()
        showSettingsPage(page, in: app)
    }

    func showSettingsPage(_ page: String, in app: XCUIApplication) {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        let row = element(MobileAccessibilityID.settingsPage(page), in: app)
        XCTAssertTrue(row.waitForExistence(timeout: timeout), "the sidebar has \(page)")
        row.tap()
    }

    /// The Done of the sheet that is up. On iPad the Settings sheet under it keeps one of its own.
    func tapDone(in app: XCUIApplication) {
        let buttons = app.buttons.matching(NSPredicate(format: "label == %@", "Done"))
        XCTAssertTrue(buttons.firstMatch.waitForExistence(timeout: timeout))
        guard let top = buttons.allElementsBoundByIndex.last(where: \.isHittable) else {
            return XCTFail("no Done can be tapped")
        }
        top.tap()
    }

    func cards(in app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: MobileAccessibilityID.clipCard)
    }

    func card(containing text: String, in app: XCUIApplication) -> XCUIElement {
        cards(in: app).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func visibleCard(containing text: String, in app: XCUIApplication) -> Bool {
        cards(in: app).matching(NSPredicate(format: "label CONTAINS %@", text))
            .allElementsBoundByIndex.contains { $0.isHittable }
    }

    func waitForSeededClips(
        in app: XCUIApplication, atLeast count: Int = 4, file: StaticString = #filePath, line: UInt = #line
    ) {
        let deadline = Date.now.addingTimeInterval(timeout)
        while cards(in: app).count < count, Date.now < deadline {
            _ = cards(in: app).firstMatch.waitForExistence(timeout: 0.5)
        }
        XCTAssertGreaterThanOrEqual(
            cards(in: app).count, count, "the seeded clips are on cards", file: file, line: line
        )
        if let seeding {
            XCTAssertEqual(
                XCTWaiter.wait(for: [seeding], timeout: timeout), .completed, "the samples are in place",
                file: file, line: line
            )
            self.seeding = nil
        }
    }

    func capture(_ name: String, _ screenshot: XCUIScreenshot = XCUIScreen.main.screenshot()) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @discardableResult
    func waitForCondition(
        timeout: TimeInterval = 10,
        pollInterval: TimeInterval = 0.05,
        _ condition: () -> Bool
    )
    -> Bool {
        if condition() { return true }
        let deadline = Date.now.addingTimeInterval(timeout)
        while Date.now < deadline {
            RunLoop.current.run(until: Date.now.addingTimeInterval(pollInterval))
            if condition() { return true }
        }
        return condition()
    }

    func waitForNonExistence(
        _ element: XCUIElement,
        timeout: TimeInterval = 5,
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let deadline = Date.now.addingTimeInterval(timeout)
        while element.exists, Date.now < deadline {
            RunLoop.current.run(until: Date.now.addingTimeInterval(0.05))
        }
        XCTAssertFalse(element.exists, message, file: file, line: line)
    }

    func waitForSettledFrame(_ item: XCUIElement, maxSteps: Int = 20) -> CGRect {
        var frame = item.frame
        for _ in 0..<maxSteps {
            RunLoop.current.run(until: Date.now.addingTimeInterval(0.05))
            let next = item.frame
            if next == frame, item.isHittable { break }
            frame = next
        }
        return frame
    }

    func withoutIdleAnimationWait(in app: XCUIApplication, perform work: () -> Void) {
        let key = "idleAnimationWaitEnabled"
        let setter = NSSelectorFromString("setIdleAnimationWaitEnabled:")
        let previous = app.responds(to: setter) ? (app.value(forKey: key) as? Bool) : nil
        if previous != nil { app.setValue(false, forKey: key) }
        defer {
            if let previous { app.setValue(previous, forKey: key) }
        }
        work()
    }

    func pressForContextMenu(
        _ target: XCUIElement, in app: XCUIApplication, duration: TimeInterval = 1.0
    ) {
        withoutIdleAnimationWait(in: app) {
            target.press(forDuration: duration)
        }
    }

    func chooseContextMenuItem(
        _ titles: String..., on target: XCUIElement, in app: XCUIApplication,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        withoutIdleAnimationWait(in: app) {
            target.press(forDuration: 1.0)
            for (index, title) in titles.enumerated() {
                let item = app.buttons[title]
                XCTAssertTrue(
                    item.waitForExistence(timeout: timeout),
                    "expected context menu item '\(title)'", file: file, line: line
                )
                tapWhenSettled(item, retries: index == titles.count - 1, file: file, line: line)
            }
        }
    }

    /// A menu item exists before its menu has finished moving in (most of all just after a rotation), and a tap on it
    /// then is lost with the menu left open. Tap once its frame holds still, and again only while the menu is still
    /// open;
    /// a submenu's parent stays on screen, so only the last item of a path is tapped again.
    private func tapWhenSettled(_ item: XCUIElement, retries: Bool, file: StaticString, line: UInt) {
        for _ in 0..<(retries ? 3 : 1) {
            let frame = waitForSettledFrame(item)
            guard item.exists else { return }
            item.tap()
            guard retries else { return }
            // Another button of the same name (a confirmation's Delete) can appear where the menu was; only the same
            // item at the same place means the menu stayed open.
            if item.waitForNonExistence(timeout: 1.5) || !item.exists || item.frame != frame { return }
        }
        XCTFail("the menu item '\(item.label)' stayed after three taps", file: file, line: line)
    }

    func openDetail(
        of target: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line
    ) {
        withoutIdleAnimationWait(in: app) {
            let editItem = app.buttons["Edit"].firstMatch
            let detailsItem = app.buttons["Details"].firstMatch
            target.press(forDuration: 1.0)
            let deadline = Date.now.addingTimeInterval(timeout)
            while !editItem.exists, !detailsItem.exists, Date.now < deadline {
                RunLoop.current.run(until: Date.now.addingTimeInterval(0.1))
            }
            let chosen = editItem.exists ? editItem : detailsItem
            XCTAssertTrue(chosen.exists, "expected Edit or Details in context menu", file: file, line: line)
            tapWhenSettled(chosen, retries: true, file: file, line: line)
        }
        XCTAssertTrue(
            element(MobileAccessibilityID.clipDetail, in: app).waitForExistence(timeout: timeout),
            "expected clip detail to open", file: file, line: line
        )
    }
}

extension XCUIApplication {
    /// XCTest logs every accessibility read inside the app's process (5,114 lines in one AX3 test); iOS then
    /// quarantined the process for its logging volume and XCTest's own fault callback crashed (December 9). With this
    /// the same test wrote 12. Not for a benchmark that measures UIKit's signposts, which this silences too.
    func quietsInProcessLogging() {
        launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
    }

    /// Presses the keyboard's Search key by typing Return into the focused field. Tapping the key fails on iOS 27
    /// simulators: they report its frame below the screen, so it cannot be scrolled into view.
    @MainActor
    func submitSearch(in field: XCUIElement) {
        field.typeText("\n")
    }

    @MainActor
    func dismissLibrarySearch() {
        buttons.matching(NSPredicate(format: "label IN %@", ["close", "Cancel"])).firstMatch.tap()
    }
}
