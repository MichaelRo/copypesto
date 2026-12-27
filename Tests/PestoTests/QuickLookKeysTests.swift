// SPDX-License-Identifier: MIT
import AppKit
import Testing
@testable import Pesto

@Suite("Keys in a preview the person clicked into")
@MainActor
struct QuickLookKeysTests {
    @Test("Esc, Space and ⌘Y close the preview, on a Hebrew keyboard too, and other keys stay with it", arguments: [
        KeyPress(code: 53, characters: "\u{1B}", closes: true),
        KeyPress(code: 49, characters: " ", closes: true),
        KeyPress(code: 16, characters: "y", flags: .command, closes: true),
        KeyPress(code: 16, characters: "ט", flags: .command, closes: true),
        KeyPress(code: 16, characters: "y", closes: false),
        KeyPress(code: 8, characters: "c", flags: .command, closes: false),
        KeyPress(code: 49, characters: " ", flags: .command, closes: false),
        KeyPress(code: 124, characters: "", closes: false)
    ])
    func whenKeyIsPressed_thenItClosesOrNot(key: KeyPress) throws {
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: key.flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: key.characters, charactersIgnoringModifiers: key.characters, isARepeat: false,
            keyCode: key.code
        ))
        #expect(QuickLookPreviewController.closesPreview(event) == key.closes)
    }

    @Test("Quick Look opens strictly above the shelf, floating window, and visible Clip window even when host is nil")
    func whenChoosingPreviewLevel_thenAlwaysAboveFloatingAndVisibleWindows() {
        let nilHost = QuickLookPreviewController.previewLevel(hostLevel: nil, visibleWindowLevels: [])
        #expect(nilHost.rawValue > NSWindow.Level.floating.rawValue)

        let floatingHost = QuickLookPreviewController.previewLevel(
            hostLevel: .floating, visibleWindowLevels: [.floating]
        )
        #expect(floatingHost.rawValue > NSWindow.Level.floating.rawValue)

        let clipWindowLevel = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        let withClipWindow = QuickLookPreviewController.previewLevel(
            hostLevel: .floating, visibleWindowLevels: [.floating, clipWindowLevel]
        )
        #expect(withClipWindow.rawValue > clipWindowLevel.rawValue)
    }
}

struct KeyPress {
    let code: UInt16
    let characters: String
    var flags: NSEvent.ModifierFlags = []
    let closes: Bool
}
