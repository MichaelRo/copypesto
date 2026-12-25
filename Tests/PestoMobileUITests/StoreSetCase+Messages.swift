// SPDX-License-Identifier: MIT
#if targetEnvironment(simulator)
import XCTest

/// Nonna's chat in the Simulator's own Messages, and Pesto's keyboard in it.
extension StoreSetCase {
    static let address = "Vico del Basilico 7, 16123 Genoa"
    /// Messages in the Simulator names its two conversations by number, and shows only the letters of the contact.
    static let nonnasNumber = "555) 564-8583", johnsNumber = "888) 555-1212"
    static let thread: [(fromNonna: Bool, text: String)] = [
        (true, "Landed?"), (false, "Yes, Nonna."), (true, "Did you eat?"), (false, "Yes, Nonna."),
        (true, "On the plane?"), (false, "Yes, Nonna."), (true, "That is not food."),
        (true, "Send me the address. I’m bringing lunch.")
    ]
    static let threadBesidePesto = Array(thread.dropLast()) + [(true, "Which flight? I’m outside with lunch.")]

    /// The chat with its field open on Pesto's keyboard, and the address among the keyboard's clips.
    func openChatWithPestoKeyboard() -> (messages: XCUIApplication, clip: XCUIElement) {
        renameContact()
        let library = launchLibrary("everyday", handsClipsToKeyboard: true)
        addPestoKeyboard()
        let messages = openMessages()
        play(Self.thread, in: messages)
        let clip = messages.buttons.matching(NSPredicate(format: "label CONTAINS %@", Self.address)).firstMatch
        var attempt = 1
        while !(showPestoKeyboard(over: messages, until: clip) && shows(Self.thread, in: messages)) {
            guard attempt < 3 else {
                XCTFail("the chat and the address never showed together: \(messages.debugDescription)")
                break
            }
            attempt += 1
            // On a busy Mac the app can be sent away before the keyboard has its clips, or the keyboard comes up empty.
            messages.terminate()
            library.activate()
            sleep(10)
            // From the Home Screen, so the status bar offers no way back to Pesto. The Simulator's Messages forgets a
            // chat when it is closed, so the chat is played again.
            XCUIDevice.shared.press(.home)
            _ = openMessages()
            play(Self.thread, in: messages)
        }
        return (messages, clip)
    }

    private func shows(_ thread: [(fromNonna: Bool, text: String)], in messages: XCUIApplication) -> Bool {
        guard let last = thread.last?.text else { return true }
        let line = messages.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", last))
            .firstMatch
        return line.waitForExistence(timeout: 5) && line.isHittable
    }

    private func showPestoKeyboard(over messages: XCUIApplication, until clip: XCUIElement) -> Bool {
        let field = messageField(in: messages)
        XCTAssertTrue(field.waitForExistence(timeout: timeout), messages.debugDescription)
        field.tap()
        if clip.waitForExistence(timeout: 4) { return true }
        let globe = messages.buttons.matching(NSPredicate(format: "label ==[c] 'next keyboard'")).firstMatch
        guard globe.waitForExistence(timeout: 3) else { return false }
        globe.press(forDuration: 0.9)
        let pesto = messages.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Pesto'")).firstMatch
        if pesto.waitForExistence(timeout: 3) { pesto.tap() }
        return clip.waitForExistence(timeout: 25)
    }

    func messageField(in messages: XCUIApplication) -> XCUIElement {
        messages.descendants(matching: .any).matching(NSPredicate(
            format: "label == 'Message' AND (elementType == %d OR elementType == %d)",
            XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue
        )).firstMatch
    }

    func openMessages() -> XCUIApplication {
        let messages = XCUIApplication(bundleIdentifier: "com.apple.MobileSMS")
        messages.launch()
        for button in ["Continue", "OK", "Not Now"] where messages.buttons[button].waitForExistence(timeout: 1) {
            messages.buttons[button].tap()
        }
        if messages.buttons["Cancel"].exists { messages.buttons["Cancel"].tap() }
        return messages
    }

    func play(_ thread: [(fromNonna: Bool, text: String)], in messages: XCUIApplication) {
        for (index, line) in thread.enumerated() {
            // The Simulator's two conversations are each other's far end: what is sent in John's arrives from Nonna.
            if index == 0 || thread[index - 1].fromNonna != line.fromNonna {
                open(line.fromNonna ? Self.johnsNumber : Self.nonnasNumber, in: messages)
            }
            send(line.text, in: messages)
        }
        open(Self.nonnasNumber, in: messages)
    }

    func open(_ number: String, in messages: XCUIApplication) {
        let back = messages.buttons["BackButton"].firstMatch
        if back.exists, back.isHittable { back.tap() }
        let row = messages.cells.matching(NSPredicate(format: "label CONTAINS %@", number)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: timeout), messages.debugDescription)
        row.tap()
        sleep(1)
    }

    func send(_ text: String, in messages: XCUIApplication) {
        let field = messageField(in: messages)
        XCTAssertTrue(field.waitForExistence(timeout: timeout), messages.debugDescription)
        field.tap()
        field.typeText(text)
        let send = messages.buttons["Send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 3))
        XCTAssertTrue(waitForCondition(timeout: 3) { send.isHittable && send.isEnabled })
        send.tap()
        XCTAssertTrue(send.waitForNonExistence(timeout: 4), "the message was sent")
        sleep(1)
    }

    func renameContact() {
        let contacts = XCUIApplication(bundleIdentifier: "com.apple.MobileAddressBook")
        contacts.launch()
        let kate = contacts.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Kate Bell'")).firstMatch
        guard kate.waitForExistence(timeout: 5) else { return }
        kate.tap()
        contacts.buttons["Edit"].firstMatch.tap()
        for (label, name) in [("First name", "Nonna"), ("Last name", ""), ("Company", "")] {
            let field = contacts.textFields[label].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5), contacts.debugDescription)
            field.tap()
            let clear = field.buttons["Clear text"].firstMatch
            if clear.waitForExistence(timeout: 1) { clear.tap() }
            if !name.isEmpty { field.typeText(name) }
        }
        contacts.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(contacts.staticTexts["Nonna"].firstMatch.waitForExistence(timeout: 5), contacts.debugDescription)
        contacts.terminate()
    }

    func addPestoKeyboard() {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        for title in ["General", "Keyboard"] {
            let item = settings.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title))
                .firstMatch
            for _ in 0..<4 where !(item.exists && item.isHittable) {
                settings.swipeUp()
            }
            item.tap()
        }
        settings.cells["KEYBOARDS"].firstMatch.tap()
        let pesto = settings.cells["net.copypesto.pesto.keyboard"].firstMatch
        if !pesto.waitForExistence(timeout: 2) {
            settings.cells["AddNewKeyboard"].firstMatch.tap()
            let candidate = settings.cells["net.copypesto.pesto"].firstMatch
            XCTAssertTrue(candidate.waitForExistence(timeout: 5), settings.debugDescription)
            candidate.tap()
        }
        XCTAssertTrue(pesto.waitForExistence(timeout: 5), settings.debugDescription)
        pesto.tap()
        let full = settings.switches["Allow Full Access"].firstMatch
        XCTAssertTrue(full.waitForExistence(timeout: 5), settings.debugDescription)
        if full.value as? String != "1" {
            // The switch stands at the row's end, on a narrow iPhone and on a wide iPad.
            full.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -44, dy: 0)).tap()
            let allow = settings.buttons["Allow"].firstMatch
            XCTAssertTrue(allow.waitForExistence(timeout: 5), settings.debugDescription)
            allow.tap()
        }
        settings.terminate()
    }
}
#endif
