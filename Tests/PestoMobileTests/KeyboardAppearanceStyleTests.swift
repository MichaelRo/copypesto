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

    @Test("a light host request during a transition never replaces the last known system appearance")
    func whenHostChangesWithIncompleteTraits_thenTheLastSystemAppearanceReturns() {
        var appearance = KeyboardAppearanceStyle()
        #expect(appearance.resolve(requested: .default, screen: .dark, inherited: .unspecified, isShown: true) == true)
        #expect(appearance.resolve(requested: .light, screen: nil, inherited: .unspecified, isShown: true) == false)
        #expect(appearance
            .resolve(requested: .default, screen: .unspecified, inherited: .unspecified, isShown: true) == true)
        #expect(appearance.resolve(requested: nil, screen: .unspecified, inherited: .light, isShown: true) == false)
    }

    @Test("inherited host trait wins over stale screen trait when field asks for default")
    func whenInheritedIsDarkAndScreenIsLight_thenInheritedWins() {
        var appearance = KeyboardAppearanceStyle()
        #expect(appearance.resolve(requested: .default, screen: .light, inherited: .dark, isShown: true) == true)
        #expect(appearance.resolve(requested: .default, screen: nil, inherited: .unspecified, isShown: true) == true)
    }

    @Test("reset clears cached system style so a prior light session does not stick on resume")
    func whenResetAfterLightSession_thenStaleLightIsCleared() {
        var appearance = KeyboardAppearanceStyle()
        #expect(appearance.resolve(requested: .default, screen: .light, inherited: .light, isShown: true) == false)
        appearance.reset()
        #expect(appearance
            .resolve(requested: .default, screen: .unspecified, inherited: .unspecified, isShown: true) == nil)
        #expect(appearance.resolve(requested: .default, screen: .light, inherited: .dark, isShown: true) == true)
    }

    @Test("the phone turns light and dark while the keyboard is open, and iOS goes on naming the style it opened in")
    func whenThePhoneChanges_thenTheKeyboardFollows() {
        var appearance = KeyboardAppearanceStyle()
        #expect(appearance.resolve(requested: .dark, screen: .dark, inherited: .dark, isShown: false) == true)
        #expect(appearance.resolve(requested: .dark, screen: .light, inherited: .dark, isShown: true) == true)
        #expect(appearance.resolve(requested: .dark, screen: .light, inherited: .light, isShown: true) == false)
        #expect(appearance.resolve(requested: .dark, screen: .light, inherited: .dark, isShown: true) == true)
    }

    @Test("a field that wants a dark keyboard on a light phone gets one from the first frame")
    func whenTheFieldWantsDark_thenDarkBeforeAndAfterTheTraitArrives() {
        var appearance = KeyboardAppearanceStyle()
        #expect(appearance.resolve(requested: .dark, screen: .light, inherited: .light, isShown: false) == true)
        #expect(appearance.resolve(requested: .dark, screen: .light, inherited: .dark, isShown: true) == true)
    }

    @Test("a request iOS did not draw the ground for is not followed: white text on light gray")
    func whenTheGroundStaysLight_thenSoDoTheKeys() {
        var appearance = KeyboardAppearanceStyle()
        #expect(appearance.resolve(requested: .dark, screen: .light, inherited: .light, isShown: true) == false)
        #expect(KeyboardAppearanceStyle.style(isDark: false) == .light)
        #expect(KeyboardAppearanceStyle.style(isDark: true) == .dark)
        #expect(KeyboardAppearanceStyle.style(isDark: nil) == .unspecified)
    }
}
