// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Mark style: tab, tint or both (ADR 0095)")
struct MarkStyleTests {
    private func decide(
        _ choice: MarkStyleChoice, _ kind: MarkCardKind, selected: Bool = false, covered: Bool = false,
        contrast: Bool = false, shapes: Bool = false
    )
    -> MarkStyle {
        MarkStyle.decide(
            choice: choice, kind: kind, isSelected: selected, isCovered: covered,
            accessibility: .init(increaseContrast: contrast, differentiateWithoutColor: shapes)
        )
    }

    @Test("the setting defaults to Both, reads Tab, Tint and Both, and an unknown value is Both")
    func whenStoredValueIsRead_thenOnlyKnownOnesCount() {
        #expect(Setting.markStyle.defaultValue == "both")
        #expect(MarkStyleChoice.allCases.map(\.title) == ["Tab", "Tint", "Both"])
        #expect(MarkStyleChoice(stored: "") == .both)
        #expect(MarkStyleChoice(stored: "glow") == .both)
        #expect(MarkStyleChoice(stored: "tint") == .tint)
        #expect(Setting.allNames.contains(Setting.markStyle.name))
    }

    @Test("a settings backup restores a known mark style and refuses an unknown one")
    func whenRestored_thenOnlyAKnownStyleIsApplied() throws {
        let defaults = ThrowawayDefaults.make()
        func restore(_ value: String) throws {
            let payload = ["version": 1, "settings": [Setting.markStyle.name: value]] as [String: Any]
            let data = try JSONSerialization.data(withJSONObject: payload)
            _ = try SettingsBackupManager.restore(from: data, into: defaults, notifying: NotificationCenter())
        }
        try restore("tint")
        #expect(defaults.string(forKey: Setting.markStyle.name) == "tint")
        try restore("glow")
        #expect(defaults.string(forKey: Setting.markStyle.name) == "tint")
    }

    @Test("a plain text card shows what each style names")
    func whenATextCardIsPlain_thenEachStyleShowsItsParts() {
        #expect(decide(.tab, .textLike) == MarkStyle(showsTab: true, showsDot: true, showsTint: false))
        #expect(decide(.tint, .textLike) == MarkStyle(showsTab: false, showsDot: true, showsTint: true))
        #expect(decide(.both, .textLike) == MarkStyle(showsTab: true, showsDot: false, showsTint: true))
    }

    @Test("the dot steps aside only where the tab and the tint both show, and never under Differentiate Without Color")
    func whenTabAndTintBothShow_thenTheDotStepsAside() {
        #expect(decide(.both, .textLike).showsDot == false)
        #expect(decide(.tint, .textLike, contrast: true).showsDot == false)
        #expect(decide(.both, .textLike, shapes: true).showsDot)
        #expect(decide(.tint, .textLike, contrast: true, shapes: true).showsDot)
        #expect(decide(.tint, .textLike).showsDot)
        #expect(decide(.tab, .textLike).showsDot)
        #expect(decide(.both, .media).showsDot)
        #expect(decide(.both, .textLike, selected: true).showsDot)
        #expect(decide(.both, .textLike, covered: true).showsDot)
    }

    @Test("a media card never tints and always shows the tab, in every style")
    func whenTheCardIsMedia_thenTabAndNeverTint() {
        for choice in MarkStyleChoice.allCases {
            for selected in [false, true] {
                let style = decide(choice, .media, selected: selected)
                #expect(style == MarkStyle(showsTab: true, showsDot: true, showsTint: false), "\(choice) \(selected)")
            }
        }
    }

    @Test("a covered card never tints and always shows the tab, in every style and kind")
    func whenTheCardIsCovered_thenTabAndNeverTint() {
        for choice in MarkStyleChoice.allCases {
            for kind in [MarkCardKind.textLike, .media] {
                let style = decide(choice, kind, covered: true)
                #expect(style == MarkStyle(showsTab: true, showsDot: true, showsTint: false), "\(choice) \(kind)")
            }
        }
    }

    @Test("a selected card steps the tint aside, keeps the dot and shows the tab even in Tint")
    func whenTheCardIsSelected_thenTheTintYieldsAndTheTabShows() {
        for choice in MarkStyleChoice.allCases {
            let style = decide(choice, .textLike, selected: true)
            #expect(style == MarkStyle(showsTab: true, showsDot: true, showsTint: false), "\(choice)")
        }
    }

    @Test("under Increase Contrast the tab shows in every style and the tint is kept where it is chosen")
    func whenContrastIsIncreased_thenTheTabShows() {
        #expect(decide(.tint, .textLike, contrast: true) == MarkStyle(showsTab: true, showsDot: false, showsTint: true))
        #expect(decide(.tab, .textLike, contrast: true) == MarkStyle(showsTab: true, showsDot: true, showsTint: false))
    }

    @Test("the whole matrix: the tab is missing only on a plain tinted text card, the dot only where tab and tint show")
    func whenEveryCombinationIsDecided_thenTheRulesHold() {
        let flags = [false, true]
        let kinds = [MarkCardKind.textLike, .media]
        for choice in MarkStyleChoice.allCases {
            for kind in kinds {
                for (selected, covered, contrast, shapes) in flags.flatMap({ a in
                    flags.flatMap { b in flags.flatMap { c in flags.map { d in (a, b, c, d) } } }
                }) {
                    let style = decide(
                        choice, kind, selected: selected, covered: covered, contrast: contrast, shapes: shapes
                    )
                    let label = "\(choice) \(kind) sel:\(selected) cov:\(covered) ic:\(contrast) dwc:\(shapes)"
                    let tintable = kind == .textLike && !selected && !covered
                    #expect(style.showsDot == (shapes || !(style.showsTab && style.showsTint)), "dot \(label)")
                    #expect(style.showsDot || style.showsTab, "no tab and no dot \(label)")
                    #expect(style.showsTint == (tintable && choice != .tab), "tint \(label)")
                    let plainTint = tintable && choice == .tint && !contrast
                    #expect(style.showsTab == !plainTint, "tab \(label)")
                    #expect(style.showsTab || style.showsTint, "unmarked \(label)")
                }
            }
        }
    }

    @Test("a picture, a GIF, a color, a link with a picture and a file thumbnail are media; the rest is text")
    func whenACardIsClassified_thenOnlyPicturesAreMedia() {
        #expect(MarkStyle.kind(type: .image, showsPicture: true) == .media)
        #expect(MarkStyle.kind(type: .image, showsPicture: false) == .media)
        #expect(MarkStyle.kind(type: .color, showsPicture: false) == .media)
        #expect(MarkStyle.kind(type: .url, showsPicture: true) == .media)
        #expect(MarkStyle.kind(type: .file, showsPicture: true) == .media)
        #expect(MarkStyle.kind(type: .code, showsPicture: true) == .media)
        #expect(MarkStyle.kind(type: .text, showsPicture: false) == .textLike)
        #expect(MarkStyle.kind(type: .code, showsPicture: false) == .textLike)
        #expect(MarkStyle.kind(type: .url, showsPicture: false) == .textLike)
        #expect(MarkStyle.kind(type: .file, showsPicture: false) == .textLike)
    }

    // MARK: Contrast under the wash

    private func grounds(dark: Bool) -> [String] {
        AppTheme.allCases.map { $0.groundHex(dark: dark) } + (dark ? ["2B2F2A", "1F2320"] : ["FFFFFF"])
    }

    private func washed(_ mark: ClipMark, dark: Bool, over ground: String) throws -> String {
        let hex = try #require(ClipMarkStyle.hex(mark, dark: dark))
        return ContrastRatio.blend(hex, over: ground, alpha: MarkStyle.tintAlpha(dark: dark))
    }

    @Test("the wash is 12 percent in light and 10 percent in dark")
    func whenTheTintIsRead_thenItsStrengthIsTheAgreedOne() {
        #expect(MarkStyle.tintAlpha(dark: false) == 0.12)
        #expect(MarkStyle.tintAlpha(dark: true) == 0.10)
    }

    @Test("muted text reads at 4.5:1 and ink at 7:1 over every mark's wash on every ground, light and dark")
    func whenACardIsTinted_thenItsTextStillReads() throws {
        for dark in [false, true] {
            let muted = dark ? "B5B9AB" : "4F544C"
            let ink = dark ? "F6EFD9" : "2B2F2A"
            for mark in ClipMark.allCases {
                for ground in grounds(dark: dark) {
                    let wash = try washed(mark, dark: dark, over: ground)
                    let label = "\(mark.rawValue) \(dark ? "dark" : "light") on \(ground)"
                    #expect(ContrastRatio.between(muted, wash) >= 4.5, "muted \(label)")
                    #expect(ContrastRatio.between(ink, wash) >= 7, "ink \(label)")
                }
            }
        }
    }

    @Test("the mark's edge reads at 3:1 on its own wash on every ground, light and dark")
    func whenACardIsTinted_thenTheMarkStillReadsOnIt() throws {
        for dark in [false, true] {
            for mark in ClipMark.allCases {
                let fill = try #require(ClipMarkStyle.hex(mark, dark: dark))
                let edge = ClipMarkStyle.needsStroke(mark, dark: dark) ? ClipMarkStyle.strokeHex : fill
                for ground in grounds(dark: dark) {
                    let wash = try washed(mark, dark: dark, over: ground)
                    let ratio = ContrastRatio.between(edge, wash)
                    #expect(ratio >= 3, "\(mark.rawValue) \(dark ? "dark" : "light") on \(ground): \(ratio)")
                }
            }
        }
    }
}
