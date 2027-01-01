// SPDX-License-Identifier: MIT
#if targetEnvironment(simulator)
import UIKit
import XCTest

/// The scenes of the App Store previews. `scripts/store-film.sh` records each between its "roll" and "cut", and reads
/// where every touch lands.
@MainActor
final class StoreFilmTests: StoreSetCase {
    private static let copied = "Table for four at Nonna’s, Friday at eight."

    func test_save() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "an iPhone's first scene")
        rehearseKeyboard()
        let app = launchLibrary("everyday", moves: true, copied: Self.copied)
        waitUntilPicturesAreDrawn(in: app)
        let paste = element(MobileAccessibilityID.clipboardOffer, in: app).buttons["Paste"].firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: timeout), app.debugDescription)
        film("save", in: app) {
            touch(paste)
            XCTAssertTrue(card(containing: "Table for four", in: app).waitForExistence(timeout: timeout))
            // The website's film goes on to find it again.
            Thread.sleep(forTimeInterval: 2.5)
            let field = app.searchFields.firstMatch
            touch(field)
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: timeout))
            if app.keys["E"].exists { app.buttons["shift"].firstMatch.tap() }
            type("eight", in: app)
            XCTAssertTrue(waitForCondition(timeout: 20) { self.cards(in: app).count == 1 }, "only the note matches")
        }
    }

    /// For the website: the App Store takes no picture of another app. Last by name, as it leaves Pesto's keyboard on.
    func test_websiteKeyboard() {
        let (messages, clip) = openChatWithPestoKeyboard()
        film("keyboard", in: messages) {
            touch(clip)
            Thread.sleep(forTimeInterval: 0.6)
            XCTAssertEqual(messageField(in: messages).value as? String, Self.address)
            touch(messages.buttons["Send"].firstMatch)
        }
    }

    /// For the website: an event's title from AutoFill, past the choice iOS gives between Apple's Passwords and Pesto.
    func test_websiteAutoFill() throws {
        turnOnPestoAutoFill()
        let (calendar, title) = try openNewEvent()
        sleep(2)
        film("autofill", in: calendar) {
            let clip = openPestoAutoFill(in: calendar, title: title, tap: touch)
            Thread.sleep(forTimeInterval: 1.2)
            touch(clip)
            XCTAssertTrue(
                waitForCondition(timeout: 5) { (title.value as? String ?? "").contains(Self.train) },
                calendar.debugDescription
            )
        }
    }

    /// For the website: the widget turns to its next clips and copies one in place.
    func test_websiteHomeScreen() {
        let board = addPestoWidget()
        film("widget", in: board) {
            touch(board.buttons["Next Clips"].firstMatch)
            Thread.sleep(forTimeInterval: 1.5)
            let clip = board.buttons.matching(NSPredicate(format: "label CONTAINS 'github.com'")).firstMatch
            XCTAssertTrue(clip.waitForExistence(timeout: timeout), board.debugDescription)
            touch(clip)
            XCTAssertTrue(board.buttons["Copied"].firstMatch.waitForExistence(timeout: 5), board.debugDescription)
        }
    }

    func test_place() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's first scene")
        let app = launchLibrary("sorting", moves: true)
        waitUntilPicturesAreDrawn(in: app)
        let recipe = card(containing: "grandmas-recipe", in: app)
        let dinner = element(MobileAccessibilityID.sidebar, in: app).staticTexts["Dinner"].firstMatch
        XCTAssertTrue(recipe.isHittable && dinner.isHittable, app.debugDescription)
        film("place", in: app) {
            say("drag", recipe.frame, to: dinner.frame)
            recipe.press(
                forDuration: 0.55, thenDragTo: dinner, withVelocity: XCUIGestureVelocity(260), thenHoldForDuration: 0.5
            )
            Thread.sleep(forTimeInterval: 1)
            touch(dinner)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertTrue(recipe.waitForExistence(timeout: timeout), "the recipe is in Dinner")
            XCTAssertFalse(card(containing: "#C85A32", in: app).exists, "the other collections are not")
        }
    }

    func test_search() {
        rehearseKeyboard()
        let app = launchLibrary("everyday", moves: true)
        waitUntilPicturesAreDrawn(in: app)
        let field = app.searchFields.firstMatch
        film("search", in: app) {
            touch(field)
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: timeout))
            if app.keys["G"].exists { app.buttons["shift"].firstMatch.tap() }
            type("gate", in: app)
            XCTAssertTrue(waitForCondition(timeout: 20) { self.cards(in: app).count == 1 }, "only the pass matches")
        }
    }

    /// A covered clip is copied, and stays covered.
    func test_secrets() {
        let app = launchLibrary("secrets", moves: true)
        waitUntilPicturesAreDrawn(in: app)
        let covered = card(containing: "4242", in: app)
        XCTAssertTrue(covered.waitForExistence(timeout: timeout), app.debugDescription)
        film("secrets", in: app) {
            touchCopyButton(of: covered)
            XCTAssertTrue(app.staticTexts["Copied"].firstMatch.waitForExistence(timeout: 3), app.debugDescription)
            Thread.sleep(forTimeInterval: 2)
            let shown = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '4242 4242'")).firstMatch
            XCTAssertFalse(shown.exists, "a covered clip is copied without being shown")
        }
    }

    /// The invitation's Copy button asks for the name; it is filled in, copied, and pasted into a new note.
    func test_snippet() {
        let app = launchLibrary("everyday", moves: true, copiesForReal: true)
        waitUntilPicturesAreDrawn(in: app)
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let dinner = pad ? element(MobileAccessibilityID.sidebar, in: app).staticTexts["Dinner"].firstMatch
            : element(MobileAccessibilityID.chipRow, in: app).buttons["Dinner"].firstMatch
        dinner.tap()
        let snippet = card(containing: "Dinner invite", in: app)
        XCTAssertTrue(snippet.waitForExistence(timeout: timeout), app.debugDescription)
        sleep(2)
        film("snippet", in: app) {
            touchCopyButton(of: snippet)
            let guest = app.textFields["Guest"].firstMatch
            XCTAssertTrue(guest.waitForExistence(timeout: timeout), app.debugDescription)
            touch(guest)
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: timeout))
            type("Marco", in: app)
            XCTAssertEqual(guest.value as? String, "Marco")
            Thread.sleep(forTimeInterval: 0.5)
            touch(app.buttons[MobileAccessibilityID.snippetCopyButton].firstMatch)
            Thread.sleep(forTimeInterval: 1.5)
            touch(element(MobileAccessibilityID.newNoteButton, in: app))
            let note = app.textViews.firstMatch
            XCTAssertTrue(note.waitForExistence(timeout: timeout), app.debugDescription)
            Thread.sleep(forTimeInterval: 1)
            // Below the title bar, which the text's frame reaches under.
            let line = CGVector(dx: 60, dy: 84)
            touch(note, at: line)
            let paste = app.menuItems["Paste"].firstMatch
            if !paste.waitForExistence(timeout: 1) { touch(note, at: line) }
            XCTAssertTrue(paste.waitForExistence(timeout: timeout), app.debugDescription)
            touch(paste)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertTrue((note.value as? String ?? "").hasPrefix("Marco, "), "\(note.value ?? "")")
        }
    }

    // MARK: - The camera

    /// The first use of a new keyboard explains itself, so it is used once before a take.
    private func rehearseKeyboard() {
        let app = launchLibrary("everyday")
        app.searchFields.firstMatch.tap()
        if app.buttons["Continue"].waitForExistence(timeout: 2) { app.buttons["Continue"].tap() }
        app.terminate()
    }

    private func film(_ scene: String, in app: XCUIApplication, _ action: () -> Void) {
        say("roll \(scene)")
        sleep(5)
        withoutIdleAnimationWait(in: app, perform: action)
        sleep(3)
        say("cut \(scene)")
        sleep(3)
    }

    private func touch(_ target: XCUIElement) {
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        let frame = target.frame
        say("touch", frame)
        target.tap()
        Thread.sleep(forTimeInterval: 0.6)
    }

    /// A tap on a card opens it. A card speaks as one element, so its button is touched where it is drawn.
    private func touchCopyButton(of card: XCUIElement) {
        XCTAssertTrue(card.waitForExistence(timeout: timeout))
        let size = card.frame.size
        touch(card, at: CGVector(dx: size.width * 0.9, dy: size.height * 0.9))
    }

    /// The place comes from the element's frame: a coordinate's `screenPoint` stays upright on an iPad held sideways.
    private func touch(_ target: XCUIElement, at offset: CGVector) {
        let origin = target.frame.origin
        say("touch", CGRect(x: origin.x + offset.dx, y: origin.y + offset.dy, width: 0, height: 0))
        target.coordinate(withNormalizedOffset: .zero).withOffset(offset).tap()
        Thread.sleep(forTimeInterval: 0.6)
    }

    private func type(_ word: String, in app: XCUIApplication) {
        for letter in word {
            let key = app.keys[String(letter)]
            say("key", key.frame)
            key.tap()
            Thread.sleep(forTimeInterval: 0.12)
        }
    }

    private func say(_ what: String, _ place: CGRect? = nil, to end: CGRect? = nil) {
        let points = [place, end].compactMap(\.self).map { " \(Int($0.midX)) \(Int($0.midY))" }.joined()
        let line = String(format: "store-film: %.3f ", Date().timeIntervalSince1970) + what + points + "\n"
        FileHandle.standardOutput.write(Data(line.utf8))
    }
}
#endif
