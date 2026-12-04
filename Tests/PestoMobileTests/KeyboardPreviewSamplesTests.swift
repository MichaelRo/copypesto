// SPDX-License-Identifier: MIT
import PestoCore
import Testing
@testable import PestoMobile

@Suite("The keyboard preview in Settings glows as the keyboard does (December 3, note 11)")
struct KeyboardPreviewSamplesTests {
    private let entries = KeyboardPreviewSamples.entries()

    @Test("every sample from an app glows at full strength in light and in dark, so no row of the preview is plain")
    func whenASampleCameFromAnApp_thenItsGlowIsNeitherMutedNorCapped() throws {
        let fromApps = entries.filter { $0.sourceColorHex != nil }
        #expect(fromApps.count >= entries.count - 2)
        for entry in fromApps {
            for isDark in [false, true] {
                let glow = try #require(CardGlow.decide(
                    colorHex: entry.sourceColorHex, themeAccentHex: WidgetSnapshot.Theme.brand.accent(dark: isDark),
                    isDark: isDark, isGlass: false, increaseContrast: false, isSelected: false
                ), "\(entry.title)")
                #expect(glow.chroma > 0.09, "\(entry.title) in \(isDark ? "dark" : "light")")
            }
        }
    }

    @Test("the first card of each column, the keyboard's top row, came from an app")
    func whenTwoRowsShow_thenTheTopRowGlows() {
        for index in stride(from: 0, to: entries.count, by: 2) where entries[index].kind != .color {
            #expect(entries[index].sourceColorHex != nil, "\(entries[index].title)")
        }
    }
}
