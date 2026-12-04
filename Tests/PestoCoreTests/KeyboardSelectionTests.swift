// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("What the keyboard offers to save from the text the person selected (ADR 0105)")
struct KeyboardSelectionTests {
    @Test("a selection is offered as it is, without the blank space around it, lines included")
    func whenTextIsSelected_thenItIsOfferedTrimmed() {
        #expect(KeyboardSelection.saveable("  lunch at noon \n") == "lunch at noon")
        #expect(KeyboardSelection.saveable("line one\nline two") == "line one\nline two")
        #expect(KeyboardSelection.saveable("a") == "a")
    }

    @Test("no selection, a blank one or one over a clip's size offers nothing")
    func whenNothingWorthSavingIsSelected_thenNothingIsOffered() {
        #expect(KeyboardSelection.saveable(nil) == nil)
        #expect(KeyboardSelection.saveable("") == nil)
        #expect(KeyboardSelection.saveable(" \n\t ") == nil)
        #expect(KeyboardSelection.saveable(String(repeating: "x", count: KeyboardSelection.maxBytes + 1)) == nil)
        #expect(KeyboardSelection.saveable(String(repeating: "x", count: KeyboardSelection.maxBytes)) != nil)
    }
}
