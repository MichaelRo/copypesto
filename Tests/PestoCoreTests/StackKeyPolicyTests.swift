// SPDX-License-Identifier: MIT
import AppKit
import Testing
@testable import PestoCore

@Suite("StackKeyPolicy: which keystroke moves a paste stack on")
struct StackKeyPolicyTests {
    private let vKey: UInt16 = 9

    @Test("a plain ⌘V is the person pasting the clip that was made ready")
    func whenCommandV_thenItIsAUserPaste() {
        #expect(StackKeyPolicy.isUserPaste(
            keyCode: vKey,
            modifiers: .command,
            pasteKeyCode: vKey,
            isOwnEvent: false
        ))
    }

    @Test("⌘V on another layout is found by the key code that layout gives V")
    func whenLayoutMovesV_thenThatKeyCounts() {
        #expect(StackKeyPolicy.isUserPaste(keyCode: 40, modifiers: .command, pasteKeyCode: 40, isOwnEvent: false))
        #expect(!StackKeyPolicy.isUserPaste(keyCode: 9, modifiers: .command, pasteKeyCode: 40, isOwnEvent: false))
    }

    @Test("a different key, or ⌘V with another modifier, is not a plain paste")
    func whenOtherKeysOrModifiers_thenNotAUserPaste() {
        #expect(!StackKeyPolicy.isUserPaste(
            keyCode: 8,
            modifiers: .command,
            pasteKeyCode: vKey,
            isOwnEvent: false
        ))
        #expect(!StackKeyPolicy.isUserPaste(keyCode: vKey, modifiers: [], pasteKeyCode: vKey, isOwnEvent: false))
        #expect(!StackKeyPolicy.isUserPaste(
            keyCode: vKey,
            modifiers: [.command, .shift],
            pasteKeyCode: vKey,
            isOwnEvent: false
        ))
        #expect(!StackKeyPolicy.isUserPaste(
            keyCode: vKey,
            modifiers: [.command, .option],
            pasteKeyCode: vKey,
            isOwnEvent: false
        ))
    }

    @Test("the ⌘V Pesto posts itself to paste the first clip is never counted as the person's")
    func whenPestosOwnEvent_thenIgnored() {
        #expect(!StackKeyPolicy.isUserPaste(
            keyCode: vKey,
            modifiers: .command,
            pasteKeyCode: vKey,
            isOwnEvent: true
        ))
    }

    @Test("caps lock and function-key bits do not hide a plain ⌘V")
    func whenIncidentalModifierBits_thenStillAUserPaste() {
        #expect(StackKeyPolicy.isUserPaste(
            keyCode: vKey, modifiers: [.command, .capsLock], pasteKeyCode: vKey, isOwnEvent: false
        ))
    }

    @Test("a ⌘V moves the stack on once the next clip is ready, however soon after the last, and not before")
    @MainActor
    func whenPastingQuickly_thenNoClipIsRepeatedOrSkipped() async throws {
        let session = StackPasteSession()
        var pasted = 0
        var made: [Int] = []
        session.watch { pasted += 1 }

        session.prepare(after: .milliseconds(30)) { made.append(1) }
        session.userPasted()
        #expect(pasted == 0, "the clip before is still on the pasteboard")

        await session.preparing?.value
        try #require(made == [1])
        session.userPasted()
        #expect(pasted == 1)

        session.stop()
        session.userPasted()
        #expect(pasted == 1)
    }
}
