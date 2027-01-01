// SPDX-License-Identifier: MIT
import AppKit
import XCTest

/// The Mac's short videos on the website. `scripts/web-film.sh` records each between its "roll" and "cut", and reads
/// where every click lands and which keys are pressed.
@MainActor
final class WebFilmTests: PestoUITestCase {
    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PESTO_WEB_FILM"] == "1", "run scripts/web-film.sh")
    }

    func test_search() {
        start()
        copy("Train to Genoa", "#2F7A49", "Lands 6:40 pm")
        showOverlay()
        film("search") {
            click(element(AccessibilityID.searchButton))
            XCTAssertTrue(element(AccessibilityID.searchField).waitUntilExists(timeout: 5))
            type("gate")
            Thread.sleep(forTimeInterval: 1)
            XCTAssertEqual(cards.count, 1, cards.allElementsBoundByIndex.map(\.label).description)
            XCTAssertTrue(cards.firstMatch.label.contains("GATE B7"))
        }
    }

    func test_stacks() throws {
        start(page: "Shopping list")
        try "com.apple.Notes".write(
            to: workDirectory.appendingPathComponent("copy-source"), atomically: true, encoding: .utf8
        )
        let clips = ["2 cups fresh basil", "1 cup grated parmesan", "½ cup toasted pine nuts"]
        copy(clips)
        showOverlay()
        try film("paste-stacks") {
            for index in clips.indices {
                if index > 0 { press("→", .rightArrow) }
                press("space", .space)
                Thread.sleep(forTimeInterval: 0.3)
            }
            click(element(AccessibilityID.pasteOneByOneButton))
            XCTAssertEqual(waitForPaste(count: 1), [clips[0]])
            for (index, step) in ["Pasting 2/3", "Pasting 3/3", "All pasted"].enumerated() {
                if index > 0 {
                    say("press ⌘V")
                    try showOnPage(clips[index])
                    send(.stackUserPaste)
                }
                let title = app.staticTexts[step]
                XCTAssertTrue(title.waitUntilExists(timeout: 5))
                if index < 2 { XCTAssertTrue(app.staticTexts[clips[index + 1]].exists, "Pesto has this clip up next") }
                say("panel", title.frame)
                Thread.sleep(forTimeInterval: 1.2)
            }
        }
    }

    /// From the second clip of a stack on, the ⌘V is the person's own and never reaches the paste log, so the page is
    /// told here what the clipboard held.
    private func showOnPage(_ text: String) throws {
        let log = try FileHandle(forWritingTo: workDirectory.appendingPathComponent("paste-log.jsonl"))
        defer { try? log.close() }
        try log.seekToEnd()
        try log.write(contentsOf: JSONEncoder().encode(["kind": "text", "text": text]) + Data("\n".utf8))
    }

    func test_fillIn() throws {
        start(page: "Reply to Maya")
        showOverlay()
        element(AccessibilityID.searchButton).click()
        XCTAssertTrue(element(AccessibilityID.searchField).waitUntilExists(timeout: 5))
        overlay.typeText("order reply")
        let snippet = cards.matching(NSPredicate(format: "value CONTAINS %@", "named Order reply")).firstMatch
        XCTAssertTrue(snippet.waitUntilExists(timeout: 5))
        parkPointer()
        try film("snippet-fill-in") {
            say("click", snippet.frame)
            snippet.doubleClick()
            let paste = element(AccessibilityID.fillInPasteButton)
            XCTAssertTrue(paste.waitUntilExists(timeout: 5))
            say(
                "panel",
                app.windows.containing(.button, identifier: AccessibilityID.fillInPasteButton).firstMatch.frame
            )
            for (field, word) in [("Name", "Maya"), ("Jars", "6")] {
                click(app.textFields[field].firstMatch)
                for letter in word {
                    say("key")
                    app.textFields[field].firstMatch.typeText(String(letter))
                }
                Thread.sleep(forTimeInterval: 0.4)
            }
            click(paste)
            let rendered = try XCTUnwrap(waitForPaste(count: 1).first)
            XCTAssertEqual(rendered, "Thanks Maya, your order of 6 jars ships Thursday.")
        }
    }

    func test_pin() {
        start(page: "Field guide")
        copy("field notes", "meeting agenda")
        showOverlay()
        film("pin-paste") {
            press("space", .space)
            press("→", .rightArrow)
            press("space", .space)
            click(element(AccessibilityID.pinSelectedButton))
            click(app.buttons["Pinned clips"].firstMatch)
            let notes = card(containing: "field notes")
            XCTAssertTrue(notes.waitUntilExists(timeout: 5))
            Thread.sleep(forTimeInterval: 0.6)
            // Both clips are still selected, and the menu would be theirs.
            press("esc", .escape)
            Thread.sleep(forTimeInterval: 1.2)
            say("click", notes.frame)
            notes.rightClick()
            click(app.menuItems["Paste As"].firstMatch)
            click(app.menuItems["Title Case"].firstMatch)
            XCTAssertEqual(waitForPaste(count: 1), ["Field Notes"])
        }
    }

    func test_import() {
        start(importing: true)
        showOverlay()
        film("import-search") {
            click(element(AccessibilityID.importOfferImportButton))
            XCTAssertTrue(element(AccessibilityID.importPreviewSheet).waitUntilExists(timeout: 10))
            say("panel", element(AccessibilityID.importPreviewSheet).frame)
            Thread.sleep(forTimeInterval: 1.5)
            click(element(AccessibilityID.importPasteConfirm))
            XCTAssertTrue(element(AccessibilityID.importPreviewSheet).waitForNonExistence(timeout: 10))
            Thread.sleep(forTimeInterval: 1)
            settingsWindow.typeKey("w", modifierFlags: .command)
            showOverlay()
            say("shelf")
            click(element(AccessibilityID.collectionChip("Recipes")))
            XCTAssertTrue(card(containing: "Trofie al pesto").waitUntilExists(timeout: 5))
            XCTAssertEqual(cards.count, 4, "the clips that came over")
        }
    }

    func test_backup() throws {
        // The sheet shows the whole path, so the folder stands where a person's own could. `web-film.sh` clears it.
        let folder = URL(fileURLWithPath: "/Users/Shared/Pesto Backups", isDirectory: true)
        try XCTSkipIf(FileManager.default.fileExists(atPath: folder.path), "\(folder.path) is somebody's")
        start(backupFolder: folder)
        send(.openSettingsAtData)
        let backup = element(AccessibilityID.backupSwitch)
        XCTAssertTrue(backup.waitUntilExists(timeout: 10))
        say("panel", settingsWindow.frame)
        film("backup-sync") {
            click(backup)
            let sheet = settingsWindow.sheets.firstMatch
            click(sheet.buttons["Choose Folder…"].firstMatch)
            Thread.sleep(forTimeInterval: 0.8)
            click(element(AccessibilityID.backupSaveButton))
            let stored = sheet.checkBoxes["I have stored my recovery key"].firstMatch
            XCTAssertTrue(stored.waitUntilExists(timeout: 10))
            say("secret")
            stored.click()
            sheet.buttons["Done"].firstMatch.click()
            XCTAssertTrue(stored.waitForNonExistence(timeout: 5))
            XCTAssertTrue(element(AccessibilityID.autoBackupNowButton).waitUntilExists(timeout: 10))
            say("hidden")
            Thread.sleep(forTimeInterval: 1.5)
        }
    }

    /// The answer is Apple Intelligence's own, so it needs a Mac that has it, and it can differ from take to take.
    func test_summarize() {
        start(page: "Team update")
        copy(
            "Thanks for coming to the tasting on Tuesday. Everyone liked the lemon version best, so that is the one we "
                + "will make. The jars are here. The boxes are not, and they will take another week. That moves our "
                + "launch from May 7 to May 14."
        )
        showOverlay()
        film("summarize") {
            let update = card(containing: "Thanks for coming")
            say("click", update.frame)
            update.rightClick()
            click(app.menuItems["AI Actions"].firstMatch)
            click(app.menus.containing(.menuItem, identifier: "Key Points").firstMatch.menuItems["Summarize"]
                .firstMatch)
            let paste = element(AccessibilityID.aiResultPasteButton)
            XCTAssertTrue(paste.waitUntilExists(timeout: 60))
            XCTAssertTrue(waitForCondition(timeout: 60) { paste.isEnabled })
            say("panel", paste.frame)
            Thread.sleep(forTimeInterval: 3)
            click(paste)
            let summary = waitForPaste(count: 1).first ?? ""
            XCTAssertTrue(summary.contains("May 14"), "the summary has the new date: \(summary)")
            Thread.sleep(forTimeInterval: 1.5)
        }
    }

    // MARK: - The camera

    /// A page with this title stands behind the shelf and shows what Pesto pastes; without one the ground is empty.
    private func start(page: String? = nil, importing: Bool = false, backupFolder: URL? = nil) {
        var defaults = [
            "hasOnboarded": "true", "cardSize": "large", "accentColorHex": "brand",
            "linkPreviewsEnabled": "false", "appearanceMode": movieAppearance
        ]
        if backupFolder != nil { defaults["autoBackupEnabled"] = "false" }
        launch(
            seed: "lunchRush", defaults: defaults, backdrop: page == nil ? "plain" : "page", motion: true,
            importFixture: importing ? "paste" : nil,
            extraEnvironment: [
                "PESTO_UITEST_PAGE_TITLE": page ?? "",
                "PESTO_UITEST_BACKUP_FOLDER": backupFolder?.path ?? "",
                "PESTO_UITEST_WALLPAPER": ProcessInfo.processInfo.environment["PESTO_WEB_WALLPAPER"] ?? ""
            ]
        )
        XCTAssertTrue(element("marketing-backdrop").waitUntilExists(timeout: 10))
    }

    /// The first clip is the newest, at the start of the shelf.
    private func copy(_ clips: String...) {
        copy(clips)
    }

    private func copy(_ clips: [String]) {
        for clip in clips.reversed() {
            copyToClipboard(clip)
            Thread.sleep(forTimeInterval: 0.6)
        }
    }

    private func film(_ scene: String, _ action: () throws -> Void) rethrows {
        Thread.sleep(forTimeInterval: 1)
        let ground = element("marketing-backdrop").frame.integral
        let region = [ground.minX, ground.minY, ground.width, ground.height].map { String(Int($0)) }
        say("roll \(scene) " + region.joined(separator: ","))
        Thread.sleep(forTimeInterval: 3.5)
        try action()
        Thread.sleep(forTimeInterval: 2.5)
        say("cut \(scene)")
        Thread.sleep(forTimeInterval: 2)
    }

    private func click(_ target: XCUIElement) {
        XCTAssertTrue(target.waitUntilExists(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
        say("click", target.frame)
        target.click()
    }

    private func press(_ name: String, _ key: XCUIKeyboardKey) {
        say("press \(name)")
        overlay.typeKey(key, modifierFlags: [])
        Thread.sleep(forTimeInterval: 0.35)
    }

    private func type(_ word: String) {
        for letter in word {
            Thread.sleep(forTimeInterval: 0.25)
            say("key")
            overlay.typeText(String(letter))
        }
    }

    private func say(_ what: String, _ place: CGRect? = nil) {
        let point = place.map { " \(Int($0.midX)) \(Int($0.midY)) \(Int($0.width)) \(Int($0.height))" } ?? ""
        let line = String(format: "web-film: %.3f ", Date().timeIntervalSince1970) + what + point + "\n"
        FileHandle.standardOutput.write(Data(line.utf8))
    }
}
