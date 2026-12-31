// SPDX-License-Identifier: MIT
import XCTest

extension PestoUITestCase {
    /// macOS starts its AutoFill helper for the first text field an app focuses, and about 170 ms later the helper
    /// holds the keyboard for up to 70 ms: a key typed then never reaches Pesto.
    private static let autoFillSettleTime: TimeInterval = 0.5

    func waitForAutoFillToSettle() {
        RunLoop.current.run(until: Date.now.addingTimeInterval(Self.autoFillSettleTime))
    }

    /// Types a new collection's name into the shelf's field and presses Return once the whole name is in it.
    func nameNewCollection(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let field = element(AccessibilityID.collectionNameField)
        XCTAssertTrue(field.waitUntilExists(timeout: 5), "collection name field missing", file: file, line: line)
        waitForAutoFillToSettle()
        field.typeText(name)
        XCTAssertEqual(field.value as? String, name, "the name field has the whole name", file: file, line: line)
        field.typeText("\r")
    }
}
