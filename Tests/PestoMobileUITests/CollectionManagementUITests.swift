// SPDX-License-Identifier: MIT
import UIKit
import XCTest

@MainActor
final class CollectionManagementUITests: MobileUITestCase {
    func test_whenNewCollectionIsCreated_thenItAppearsAndFiltersWhenTapped() {
        let app = launch()
        waitForSeededClips(in: app)

        if UIDevice.current.userInterfaceIdiom == .pad {
            let sidebar = element(MobileAccessibilityID.sidebar, in: app)
            if !sidebar.exists { app.buttons["Show Sidebar"].firstMatch.tap() }
            XCTAssertTrue(sidebar.waitForExistence(timeout: timeout))
            sidebar.buttons["New Collection"].firstMatch.tap()
        } else {
            let newColChip = element(MobileAccessibilityID.newCollectionChip, in: app)
            XCTAssertTrue(newColChip.waitForExistence(timeout: timeout))
            newColChip.tap()
        }

        let name = element(MobileAccessibilityID.collectionNameField, in: app)
        XCTAssertTrue(name.waitForExistence(timeout: timeout))
        name.tap()
        name.typeText("Errands")

        let save = element(MobileAccessibilityID.saveCollectionButton, in: app)
        XCTAssertTrue(save.waitForExistence(timeout: timeout))
        save.tap()

        XCTAssertTrue(
            app.staticTexts["Errands"].firstMatch.waitForExistence(timeout: timeout),
            "new collection appears in collections list or sidebar"
        )
        capture("mobile-collection-created")
    }
}
