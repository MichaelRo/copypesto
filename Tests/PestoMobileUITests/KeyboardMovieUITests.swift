// SPDX-License-Identifier: MIT
#if targetEnvironment(simulator)
import UIKit
import XCTest

@MainActor
final class KeyboardMovieUITests: MobileUITestCase {
    private func tap(_ title: String, in app: XCUIApplication) {
        let item = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch
        XCTAssertTrue(item.exists || item.waitForExistence(timeout: 3), app.debugDescription)
        item.tap()
    }

    private func configureKeyboard() {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        tap("General", in: settings)
        tap("Keyboard", in: settings)
        settings.cells["KEYBOARDS"].firstMatch.tap()
        let pesto = settings.cells["net.copypesto.pesto.keyboard"].firstMatch
        if !pesto.exists {
            let add = settings.cells["AddNewKeyboard"].firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 5), settings.debugDescription)
            add.tap()
            let candidate = settings.cells["net.copypesto.pesto"].firstMatch
            XCTAssertTrue(candidate.waitForExistence(timeout: 3), settings.debugDescription)
            candidate.tap()
        }
        XCTAssertTrue(pesto.waitForExistence(timeout: 3), settings.debugDescription)
        pesto.tap()
        let full = settings.switches["Allow Full Access"].firstMatch
        XCTAssertTrue(full.waitForExistence(timeout: 5), settings.debugDescription)
        if full.value as? String != "1" {
            full.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5)).tap()
            tap("Allow", in: settings)
        }
        XCTAssertEqual(full.value as? String, "1")
    }

    func test_whenConfiguredInADisposableSimulator_thenTheRealKeyboardInsertsASavedClip() throws {
        let env = ProcessInfo.processInfo.environment
        let isDisposableMovieSim = env["PESTO_MOVIE_SIM"] != nil
            && env["PESTO_MOVIE_SIM"] == env["SIMULATOR_UDID"]
            && env["SIMULATOR_DEVICE_NAME"]?.hasPrefix("Pesto Keyboard Preview ") == true
            && env["PESTO_MOVIE_NAME"] == env["SIMULATOR_DEVICE_NAME"]
        try XCTSkipUnless(
            env["PESTO_UITEST_KEYBOARD"] == "1" || isDisposableMovieSim,
            "Set PESTO_UITEST_KEYBOARD=1 on a disposable simulator to run real keyboard extension UI tests"
        )
        let app = XCUIApplication()
        app.launch()
        let skip = element(MobileAccessibilityID.welcomeSkip, in: app)
        if skip.exists || skip.waitForExistence(timeout: 1) { skip.tap() }
        let newNote = element(MobileAccessibilityID.newNoteButton, in: app)
        XCTAssertTrue(newNote.waitForExistence(timeout: 8), app.debugDescription)
        let text = "Boarding at Gate B7"
        if !card(containing: text, in: app).exists {
            newNote.tap()
            let editor = app.textViews.firstMatch
            XCTAssertTrue(editor.waitForExistence(timeout: 6), app.debugDescription)
            editor.tap()
            editor.typeText(text)
            app.buttons["Save"].firstMatch.tap()
            XCTAssertTrue(card(containing: text, in: app).waitForExistence(timeout: 6))
        }
        configureKeyboard()
        let host = XCUIApplication(bundleIdentifier: "com.apple.mobilecal")
        let rehearsal = prepareDraft(in: host, text: text)
        rehearsal.tap()
        let tip = host.buttons["Continue"].firstMatch
        if tip.waitForExistence(timeout: 2) { tip.tap() }

        let key = prepareDraft(in: host, text: text)
        let frame = key.frame
        let x = Int(1000 * frame.midX / host.frame.width)
        let y = Int(1000 * frame.midY / host.frame.height)
        XCTContext.runActivity(named: "Keyboard movie ready \(x) \(y)") { _ in }
        sleep(3)
        key.tap()
        XCTAssertEqual(host.textViews["title-field"].firstMatch.value as? String, text)
        sleep(5)
        XCTAssertFalse(tip.exists)
    }

    private func prepareDraft(in host: XCUIApplication, text: String) -> XCUIElement {
        host.launch()
        if host.buttons["Continue"].firstMatch
            .waitForExistence(timeout: 1) { host.buttons["Continue"].firstMatch.tap() }
        let compose = host.buttons["add-plus-button"].firstMatch
        XCTAssertTrue(compose.waitForExistence(timeout: 2), host.debugDescription)
        compose.tap()
        let draft = host.textViews["title-field"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 4), host.debugDescription)
        XCTAssertTrue([nil, "", "Title"].contains(draft.value as? String))
        if !host.keyboards.firstMatch.exists { draft.tap() }
        let key = host.buttons.matching(NSPredicate(format: "label == %@", text)).firstMatch
        if !key.exists {
            let globe = host.buttons["Next keyboard"].firstMatch
            XCTAssertTrue(globe.waitForExistence(timeout: 2), host.debugDescription)
            globe.press(forDuration: 0.8)
            let pesto = host.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS 'Pesto'")).firstMatch
            XCTAssertTrue(pesto.waitForExistence(timeout: 3), host.debugDescription)
            pesto.tap()
        }
        XCTAssertTrue(key.waitForExistence(timeout: 8), host.debugDescription)
        return key
    }
}
#endif
