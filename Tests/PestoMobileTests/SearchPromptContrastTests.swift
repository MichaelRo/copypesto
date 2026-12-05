// SPDX-License-Identifier: MIT
import PestoCore
import Testing
@testable import PestoMobile

@Suite("The library search prompt reads clearly across every theme ground")
struct SearchPromptContrastTests {
    @Test("default prompt ink clears 4.5:1 on every theme ground and search pill in light and dark")
    func whenDefaultContrast_thenEveryThemeMeetsMinimumRatio() {
        for theme in AppTheme.allCases {
            let lightGround = theme.groundHex(dark: false)
            let lightPill = ContrastRatio.blend("767680", over: lightGround, alpha: 0.12)
            let lightInk = SearchPromptStyle.hex(dark: false, highContrast: false)
            #expect(ContrastRatio.between(lightInk, lightGround) >= 4.5)
            #expect(ContrastRatio.between(lightInk, lightPill) >= 4.5)

            let darkGround = theme.groundHex(dark: true)
            let darkGlass = ContrastRatio.blend("FFFFFF", over: darkGround, alpha: 0.10)
            let darkInk = SearchPromptStyle.hex(dark: true, highContrast: false)
            #expect(ContrastRatio.between(darkInk, darkGround) >= 4.5)
            #expect(ContrastRatio.between(darkInk, darkGlass) >= 4.5)
        }
    }

    @Test("Increase Contrast raises the prompt contrast further in both light and dark")
    func whenHighContrast_thenContrastIncreasesOverDefault() {
        for theme in AppTheme.allCases {
            for isDark in [false, true] {
                let ground = theme.groundHex(dark: isDark)
                let standard = ContrastRatio.between(
                    SearchPromptStyle.hex(dark: isDark, highContrast: false),
                    ground
                )
                let increased = ContrastRatio.between(
                    SearchPromptStyle.hex(dark: isDark, highContrast: true),
                    ground
                )
                #expect(increased > standard)
                #expect(increased >= 7.0)
            }
        }
    }
}
