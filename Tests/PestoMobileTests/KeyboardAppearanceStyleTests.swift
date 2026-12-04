// SPDX-License-Identifier: MIT
import Testing
import UIKit

@Suite("The keyboard looks like the one the text field asked for")
struct KeyboardAppearanceStyleTests {
    @Test("a field that asks for a dark or light keyboard gets it; default follows the system")
    func whenFieldAsks_thenTheKeyboardFollows() {
        #expect(KeyboardAppearanceStyle.style(for: .dark) == .dark)
        #expect(KeyboardAppearanceStyle.style(for: .light) == .light)
        #expect(KeyboardAppearanceStyle.style(for: .default) == .unspecified)
        #expect(KeyboardAppearanceStyle.style(for: nil) == .unspecified)
    }

    @Test("a field that asks for nothing follows the phone's setting, whatever the field before it asked for")
    func whenFieldAsksForNothing_thenThePhonesSettingDecides() {
        #expect(KeyboardAppearanceStyle.isDark(requested: .default, system: .dark) == true)
        #expect(KeyboardAppearanceStyle.isDark(requested: .default, system: .light) == false)
        #expect(KeyboardAppearanceStyle.isDark(requested: nil, system: .dark) == true)
        #expect(KeyboardAppearanceStyle.isDark(requested: .default, system: nil) == nil)
    }

    @Test("a field's own request wins over the phone's setting")
    func whenFieldAsks_thenItsRequestWins() {
        #expect(KeyboardAppearanceStyle.isDark(requested: .dark, system: .light) == true)
        #expect(KeyboardAppearanceStyle.isDark(requested: .light, system: .dark) == false)
    }
}
