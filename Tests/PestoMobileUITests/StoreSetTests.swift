// SPDX-License-Identifier: MIT
#if targetEnvironment(simulator)
import UIKit
import XCTest

/// The screens inside the App Store pictures (`docs/pictures.md`), each a capture of the real app, the real keyboard
/// and
/// the real Messages. `scripts/store-set.sh` runs it on a disposable Simulator, whose contact and messages it changes.
@MainActor
final class StoreSetTests: StoreSetCase {
    // MARK: - Pesto

    func test_library() {
        let app = launchLibrary("everyday")
        XCTAssertTrue(
            card(containing: "Pesto User Guide", in: app).waitForExistence(timeout: timeout),
            "the sample library is complete"
        )
        capture("library")
    }

    func test_search() {
        let app = launchLibrary("everyday")
        let field = app.searchFields.firstMatch
        field.tap()
        // Typed on the keys, as a person does, so the keyboard shows its suggestions.
        if app.buttons["Continue"].waitForExistence(timeout: 2) { app.buttons["Continue"].tap() }
        XCTAssertTrue(
            waitForCondition(timeout: 10) { app.keys["g"].isHittable || app.keys["G"].isHittable },
            "the keys are up"
        )
        if app.keys["G"].exists { app.buttons["shift"].firstMatch.tap() }
        for letter in ["g", "a", "t", "e"] {
            app.keys[letter].tap()
        }
        XCTAssertTrue(
            waitForCondition(timeout: 20) { self.cards(in: app).count == 1 },
            "only the boarding pass matches"
        )
        sleep(2)
        capture("search")
    }

    func test_secrets() {
        _ = launchLibrary("secrets")
        capture("secrets")
    }

    func test_synced() {
        _ = launchLibrary("synced")
        capture("synced")
    }

    func test_snippet() {
        let app = launchLibrary("everyday")
        let snippet = card(containing: "Dinner invite", in: app)
        for _ in 0..<5 where !snippet.isHittable {
            app.swipeUp()
        }
        snippet.tap()
        XCTAssertTrue(element(MobileAccessibilityID.snippetFillSheet, in: app).waitForExistence(timeout: timeout))
        sleep(2)
        capture("snippet-empty")
        let guest = app.textFields["Guest"].firstMatch
        XCTAssertTrue(guest.waitForExistence(timeout: timeout), app.debugDescription)
        guest.tap()
        sleep(2)
        capture("snippet-asks")
        for letter in ["M", "a", "r", "c", "o"] {
            app.keys[letter].tap()
        }
        XCTAssertEqual(guest.value as? String, "Marco")
        sleep(1)
        capture("snippet-filled")
    }

    // MARK: - Home Screen

    /// The real widget on the real Home Screen, for the website: App Store pictures show no other app's icon.
    func test_widget() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "an iPhone's Home Screen")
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
        capture("widget")
    }

    // MARK: - Messages

    func test_keyboard() {
        let (messages, clip) = openChatWithPestoKeyboard()
        sleep(2)
        capture("keyboard-before")
        clip.tap()
        for index in 1...6 {
            capture("keyboard-inserted-\(index)")
        }
        XCTAssertEqual(messageField(in: messages).value as? String, Self.address)
    }

    /// On an iPad: Nonna's chat beside Pesto, and the boarding pass held over it while `store-set.sh` takes the
    /// picture.
    func test_drag() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "two apps side by side")
        renameContact()
        let app = launchLibrary("everyday")
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            // At times SpringBoard measures an iPad held sideways as if it stood upright.
            let upright = board.frame.height > board.frame.width
            return board.coordinate(withNormalizedOffset: upright ? CGVector(dx: 1 - y, dy: x) : CGVector(dx: x, dy: y))
        }
        func drag(_ start: XCUICoordinate, to end: XCUICoordinate) {
            start.press(forDuration: 0.2, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
            sleep(1)
        }
        func tile(_ bundle: String, _ half: String) {
            // Pulling a full-screen window by its corner gives it the buttons that place it.
            drag(point(0.99, 0.986), to: point(0.709, 0.84))
            let controls = board.buttons["window-controls:\(bundle)"].firstMatch
            XCTAssertTrue(controls.waitForExistence(timeout: 5), board.debugDescription)
            controls.press(forDuration: 1.2)
            let place = board.buttons[half].firstMatch
            XCTAssertTrue(place.waitForExistence(timeout: 5), board.debugDescription)
            place.tap()
            sleep(2)
        }
        XCUIDevice.shared.press(.home)
        sleep(2)
        let messages = openMessages()
        play(Self.threadBesidePesto, in: messages)
        let hide = messages.keyboards.buttons["Hide keyboard"].firstMatch
        if hide.exists { hide.tap() }
        tile("com.apple.MobileSMS", "Left")
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        sleep(2)
        tile("net.copypesto.pesto", "Right")
        /// The bar between the halves: a narrow chat, a wide library.
        func bar(_ x: CGFloat) -> XCUICoordinate {
            messages.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
                dx: x,
                dy: messages.windows.firstMatch.frame.height / 2
            ))
        }
        let wide = messages.windows.firstMatch.frame.width
        drag(bar(wide + 5), to: bar(wide * 0.7))
        sleep(1)
        capture("drag-ready")
        let pass = card(containing: "Picture", in: app)
        XCTAssertTrue(pass.isHittable, app.debugDescription)
        // swiftlint:disable:next no_print_in_release
        print("store-set: holding")
        fflush(stdout)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 1,
            thenDragTo: messages.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.72)),
            withVelocity: XCUIGestureVelocity(500),
            thenHoldForDuration: 7
        )
        sleep(2)
        capture("drag-dropped")
    }
}
#endif
