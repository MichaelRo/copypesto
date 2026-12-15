// SPDX-License-Identifier: MIT
import UIKit
import XCTest

@MainActor
final class CrossPlatformSyncUITests: MobileUITestCase {
    private func envValue(_ key: String) -> String? {
        let env = ProcessInfo.processInfo.environment
        guard let value = env[key] ?? env["TEST_RUNNER_\(key)"], !value.isEmpty else { return nil }
        return value
    }

    private func requiredEnv(_ key: String) throws -> String {
        guard let value = envValue(key) else {
            throw XCTSkip("\(key) is not set (run via scripts/test-cross-platform-sync.sh)")
        }
        return value
    }

    private func pestologCount(in syncFolder: URL) -> Int {
        guard let all = FileManager.default.enumerator(
            at: syncFolder, includingPropertiesForKeys: nil
        )?.allObjects as? [URL] else { return 0 }
        return all.count { $0.pathExtension == "pestolog" }
    }

    private func joinSyncFolder(in app: XCUIApplication, recoveryKey: String) {
        element(MobileAccessibilityID.settingsButton, in: app).tap()
        let syncLink = element(MobileAccessibilityID.syncSettingsLink, in: app)
        for _ in 0..<8 where !syncLink.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(syncLink.waitForExistence(timeout: timeout))
        syncLink.tap()
        XCTAssertTrue(element(MobileAccessibilityID.syncStatus, in: app).waitForExistence(timeout: timeout))

        let turnOn = element(MobileAccessibilityID.syncTurnOnButton, in: app)
        XCTAssertTrue(turnOn.waitForExistence(timeout: timeout))
        turnOn.tap()
        let confirm = app.buttons["Turn On"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: timeout))
        confirm.tap()

        let enterKey = element(MobileAccessibilityID.syncEnterRecoveryKeyButton, in: app)
        XCTAssertTrue(enterKey.waitForExistence(timeout: timeout))
        enterKey.tap()

        let field = element(MobileAccessibilityID.syncRecoveryKeyField, in: app)
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        field.typeText(recoveryKey)
        app.buttons["Continue"].firstMatch.tap()

        let join = app.buttons["Join and Merge"].firstMatch
        XCTAssertTrue(join.waitForExistence(timeout: timeout))
        join.tap()

        let back = app.navigationBars.buttons["Settings"].firstMatch
        if back.waitForExistence(timeout: timeout) { back.tap() }
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: timeout) { done.tap() }
    }

    func test_whenMobileJoinsCrossPlatformSync_thenPullsPriorPeersAndPushesOwnClip() throws {
        let syncFolderPath = try requiredEnv("PESTO_XPLAT_SYNC_FOLDER")
        let recoveryKey = try requiredEnv("PESTO_XPLAT_RECOVERY_KEY")
        let macMarker = try requiredEnv("PESTO_XPLAT_MAC_MARKER")
        let ownMarker = try requiredEnv("PESTO_XPLAT_OWN_MARKER")
        let phoneMarker = envValue("PESTO_XPLAT_PHONE_MARKER")

        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let syncFolder = URL(fileURLWithPath: syncFolderPath, isDirectory: true)
        let initialSegments = pestologCount(in: syncFolder)

        let app = launch(environment: [
            "PESTO_UITEST_SESSION": "xplat-\(isPad ? "ipad" : "iphone")-\(UUID().uuidString.prefix(8))",
            "PESTO_UITEST_SEED": "empty",
            "PESTO_UITEST_SYNC_FOLDER": syncFolderPath,
            "PESTO_UITEST_DEFAULT_syncEnabled": "false",
            "PESTO_UITEST_DEFAULT_uitestAuthenticationGranted": "true"
        ])
        joinSyncFolder(in: app, recoveryKey: recoveryKey)

        XCTAssertTrue(
            card(containing: macMarker, in: app).waitForExistence(timeout: 20),
            "Mobile peer pulls Mac clip (\(macMarker)) over shared sync folder"
        )
        if let phoneMarker {
            XCTAssertTrue(
                card(containing: phoneMarker, in: app).waitForExistence(timeout: 20),
                "iPad peer pulls iPhone clip (\(phoneMarker)) over shared sync folder"
            )
        }

        let newNote = element(MobileAccessibilityID.newNoteButton, in: app)
        XCTAssertTrue(newNote.waitForExistence(timeout: timeout))
        newNote.tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: timeout))
        editor.tap()
        editor.typeText(ownMarker)
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(card(containing: ownMarker, in: app).waitForExistence(timeout: timeout))

        XCTAssertTrue(
            waitForCondition(timeout: 20) { self.pestologCount(in: syncFolder) > initialSegments },
            "Mobile peer writes its own .pestolog segment into shared sync folder"
        )
    }
}
