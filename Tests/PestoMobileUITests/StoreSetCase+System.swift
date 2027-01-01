// SPDX-License-Identifier: MIT
#if targetEnvironment(simulator)
import UIKit
import XCTest

/// Pesto inside iOS itself: its widget on the Home Screen, and its clips behind AutoFill.
extension StoreSetCase {
    static let train = "Train to Genoa 9:12"

    var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    /// The Home Screen with Pesto's widget on it, showing the sample clips.
    @discardableResult
    func addPestoWidget() -> XCUIApplication {
        // Opened once, so iOS lists the widget.
        launchLibrary("everyday", handsClipsToKeyboard: true).terminate()
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCUIDevice.shared.press(.home)
        sleep(1)
        let icon = board.icons["Pesto"].firstMatch
        if !icon.isHittable { board.swipeLeft() }
        XCTAssertTrue(waitForCondition(timeout: 5) { icon.isHittable }, board.debugDescription)
        // The icon of the test itself goes to the App Library.
        let runner = board.icons.matching(NSPredicate(format: "label BEGINSWITH 'PestoMobileUITests'")).firstMatch
        runner.press(forDuration: 1.2)
        board.buttons["Remove App"].firstMatch.tap()
        board.alerts.buttons["Remove from Home Screen"].firstMatch.tap()
        XCTAssertTrue(runner.waitForNonExistence(timeout: 5), board.debugDescription)
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 1.8)
        board.buttons["Edit"].firstMatch.tap()
        board.buttons["Add Widget"].firstMatch.tap()
        let field = board.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout), board.debugDescription)
        field.tap()
        field.typeText("Pesto")
        let pesto = board.collectionViews.cells.matching(NSPredicate(format: "label BEGINSWITH 'Pesto'")).firstMatch
        XCTAssertTrue(pesto.waitForExistence(timeout: timeout), board.debugDescription)
        pesto.tap()
        sleep(2)
        board.swipeLeft()
        sleep(1)
        board.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch.tap()
        sleep(1)
        XCUIDevice.shared.press(.home)
        _ = launchLibrary("everyday", handsClipsToKeyboard: true)
        XCUIDevice.shared.press(.home)
        sleep(8)
        return board
    }

    func turnOnPestoAutoFill() {
        // Opened once and left with Home, which hands over its clips. Ended sooner, a new device has none to pick from.
        launchLibrary("booking", handsClipsToKeyboard: true)
        XCUIDevice.shared.press(.home)
        sleep(5)
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        for title in ["General", "AutoFill & Passwords"] {
            let item = settings.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title))
                .firstMatch
            for _ in 0..<4 where !(item.exists && item.isHittable) {
                settings.swipeUp()
            }
            XCTAssertTrue(item.waitForExistence(timeout: 5), settings.debugDescription)
            item.tap()
        }
        let pesto = settings.switches.matching(NSPredicate(format: "label BEGINSWITH 'Pesto'")).firstMatch
        XCTAssertTrue(pesto.waitForExistence(timeout: 5), settings.debugDescription)
        if pesto.value as? String != "1" {
            pesto.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -44, dy: 0)).tap()
        }
        XCTAssertTrue(waitForCondition(timeout: 5) { pesto.value as? String == "1" }, settings.debugDescription)
        settings.terminate()
    }

    /// A new event in Calendar with its empty title in focus, on the day an iPad's status bar shows in these
    /// recordings.
    func openNewEvent() throws -> (calendar: XCUIApplication, title: XCUIElement) {
        let calendar = XCUIApplication(bundleIdentifier: "com.apple.mobilecal")
        calendar.launch()
        let welcome = calendar.buttons["Continue"].firstMatch
        if welcome.waitForExistence(timeout: 5) { welcome.tap() }
        // Calendar's first start asks for contacts and location. Left alone, XCUITest answers and gets lost in
        // Contacts.
        let refuse = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don\u{2019}t Allow"].firstMatch
        while refuse.waitForExistence(timeout: 4) {
            refuse.tap()
        }
        // The first start's screen can animate on behind the alerts, and every step then waits a minute for it to end.
        calendar.terminate()
        let day = try XCTUnwrap(Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: .now))
        try XCUIDevice.shared.system.open(XCTUnwrap(URL(string: "calshow:\(day.timeIntervalSinceReferenceDate)")))
        // Held rather than added with the plus, which starts an event at the hour of the recording.
        let nine = calendar.otherElements.matching(NSPredicate(format: "label MATCHES '9:00.AM'")).firstMatch
        XCTAssertTrue(nine.waitForExistence(timeout: timeout), calendar.debugDescription)
        sleep(1)
        for _ in 0..<4 where nine.frame.minY < calendar.frame.height * 0.3 {
            calendar.swipeDown(velocity: .slow)
        }
        let title = calendar.descendants(matching: .any).matching(NSPredicate(
            format: "(label == 'Title' OR placeholderValue == 'Title') AND (elementType == %d OR elementType == %d)",
            XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue
        )).firstMatch
        nine.press(forDuration: 1.2)
        XCTAssertTrue(title.waitForExistence(timeout: timeout), calendar.debugDescription)
        if calendar.buttons["Continue"].waitForExistence(timeout: 2) { calendar.buttons["Continue"].tap() }
        return (calendar, title)
    }

    /// From an event's empty title to Pesto's clips, past the choice iOS gives between Apple's Passwords and Pesto.
    func openPestoAutoFill(
        in calendar: XCUIApplication, title: XCUIElement, tap: (XCUIElement) -> Void
    )
    -> XCUIElement {
        tap(title)
        let menu = calendar.menuItems["AutoFill"].firstMatch
        if !menu.waitForExistence(timeout: 2) { tap(title) }
        tap(menu)
        tap(calendar.buttons["Passwords"].firstMatch)
        let pesto = calendar.buttons["Pesto"].firstMatch
        XCTAssertTrue(pesto.waitForExistence(timeout: timeout), calendar.debugDescription)
        // A tap while the choice is still coming in is lost.
        Thread.sleep(forTimeInterval: 1.5)
        tap(pesto)
        let clip = calendar.buttons.matching(NSPredicate(format: "label CONTAINS %@", Self.train)).firstMatch
        XCTAssertTrue(clip.waitForExistence(timeout: timeout), calendar.debugDescription)
        // iOS can place a card of this sheet far off the screen at first, and a tap there lands on the card beside it.
        XCTAssertTrue(
            waitForCondition(timeout: timeout) { calendar.frame.contains(clip.frame) }, calendar.debugDescription
        )
        return clip
    }
}
#endif
