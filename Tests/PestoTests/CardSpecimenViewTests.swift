// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import PestoCore
import SwiftData
import SwiftUI
import Testing
@testable import Pesto

@Suite("Mac card specimen palette contrast and routing")
@MainActor
struct CardSpecimenViewTests {
    @Test("syntax and diff colors in CardSpecimenPalette meet WCAG AA (>= 4.5:1) across all 4 AppThemes")
    func whenCheckedAcrossAllThemes_thenSyntaxAndDiffColorsMeetWCAGAA() {
        for theme in AppTheme.allCases {
            for dark in [false, true] {
                let ground = theme.cardHex(dark: dark)
                let stringRatio = ContrastRatio.between(CardSpecimenPalette.stringHex(dark: dark), ground)
                let commentRatio = ContrastRatio.between(
                    CardSpecimenPalette.commentHex(dark: dark, increaseContrast: false), ground
                )
                let highCommentRatio = ContrastRatio.between(
                    CardSpecimenPalette.commentHex(dark: dark, increaseContrast: true), ground
                )
                let addedRatio = ContrastRatio.between(CardSpecimenPalette.diffAddedHex(dark: dark), ground)
                let removedRatio = ContrastRatio.between(CardSpecimenPalette.diffRemovedHex(dark: dark), ground)

                #expect(stringRatio >= 4.5, "\(theme) dark=\(dark) string=\(stringRatio)")
                #expect(commentRatio >= 4.5, "\(theme) dark=\(dark) comment=\(commentRatio)")
                #expect(highCommentRatio >= 7.0, "\(theme) dark=\(dark) highComment=\(highCommentRatio)")
                #expect(addedRatio >= 4.5, "\(theme) dark=\(dark) added=\(addedRatio)")
                #expect(removedRatio >= 4.5, "\(theme) dark=\(dark) removed=\(removedRatio)")
            }
        }
    }

    @Test("translucent split-alpha color cards compute WCAG-compliant ink against the opaque bottom swatch")
    func whenTranslucentColorChecked_thenOpaqueInkMeetsWCAGAA() throws {
        let samples = [
            "rgba(20, 30, 40, 0.25)",
            "rgba(82, 157, 110, 0.4)",
            "rgba(240, 240, 240, 0.25)"
        ]
        for raw in samples {
            let fill = try #require(ColorLiteralParser.color(fromWholeString: raw))
            let opaqueHex = String(fill.opaqueHexString.dropFirst())
            for dark in [false, true] {
                let ink = ClipboardCard.colorCardInk(for: fill, backdropIsDark: dark)
                let inkHex = ink == .white ? "FFFFFF" : "000000"
                let ratio = ContrastRatio.between(inkHex, opaqueHex)
                #expect(ratio >= 4.5, "\(raw) dark=\(dark) ink=\(inkHex) on \(opaqueHex) ratio=\(ratio)")
            }
        }
    }

    @Test("CardSpecimenPalette.languageLabel preserves standard acronyms and casing")
    func whenLanguageFormatted_thenUsesProperAcronyms() {
        #expect(CardSpecimenPalette.languageLabel("json") == "JSON")
        #expect(CardSpecimenPalette.languageLabel("sql") == "SQL")
        #expect(CardSpecimenPalette.languageLabel("typescript") == "TypeScript")
        #expect(CardSpecimenPalette.languageLabel("bash") == "Shell")
        #expect(CardSpecimenPalette.languageLabel("swift") == "Swift")
    }

    @Test("ClipboardCard.specimen routes diverse clips cleanly and enforces Gate 0 on secrets and privacy cover")
    func whenDiverseClipsBuilt_thenSpecimenRoutesSafely() {
        let emailItem = ClipboardItem(
            type: .text, previewText: "orders@copypesto.net", contentHash: "e1", byteSize: 20,
            deviceID: "d", sequenceNumber: 1
        )
        let emailCard = ClipboardCard(item: emailItem)
        #expect(emailCard.specimen == .entity(.email(local: "orders", domain: "copypesto.net")))

        let coveredCard = ClipboardCard(item: emailItem, isPrivacyBlurred: true)
        #expect(coveredCard.specimen == .standard)

        let secretItem = ClipboardItem(
            type: .text, previewText: "•••• 4242", sensitivity: .creditCard,
            sensitivityMaskedPreview: "•••• 4242", contentHash: "s1", byteSize: 16,
            deviceID: "d", sequenceNumber: 2
        )
        let secretCard = ClipboardCard(item: secretItem)
        #expect(secretCard.specimen == .standard)

        let jsonItem = ClipboardItem(
            type: .code, previewText: #"{"mode":"calm","fps":60}"#, contentHash: "j1", byteSize: 24,
            deviceID: "d", sequenceNumber: 3
        )
        let jsonCard = ClipboardCard(item: jsonItem, detectedLanguage: "json")
        if case let .code(.jsonObject(pairs, totalKeys)) = jsonCard.specimen {
            #expect(totalKeys == 2)
            #expect(pairs.count == 2)
        } else {
            Issue.record("Expected JSON object code specimen, got \(jsonCard.specimen)")
        }

        let linkItem = ClipboardItem(
            type: .url, previewText: "https://github.com/MichaelRo/copypesto/pull/525",
            contentHash: "l1", byteSize: 47, deviceID: "d", sequenceNumber: 4
        )
        let linkCard = ClipboardCard(item: linkItem)
        if case let .hostFirstLink(_, shape) = linkCard.specimen {
            #expect(shape == .repository(host: "github.com", owner: "MichaelRo", repo: "copypesto", detail: "PR #525"))
        } else {
            Issue.record("Expected GitHub repository link specimen, got \(linkCard.specimen)")
        }
    }

    @Test("renders 20-card Light and Dark specimen contact sheets when PESTO_RENDER_SHOWCASE_DIR is set")
    func whenShowcaseEnvSet_thenRendersLightAndDarkSheets() throws {
        guard let dir = ProcessInfo.processInfo.environment["PESTO_RENDER_SHOWCASE_DIR"], !dir.isEmpty else {
            return
        }
        let container = try ModelContainerSetup.makeInMemory()
        let items = Self.makeShowcaseItems(in: ModelContext(container), now: Date())

        for (scheme, suffix) in [(ColorScheme.light, "light"), (ColorScheme.dark, "dark")] {
            let ground = try #require(Color(hex: scheme == .dark ? "1C211E" : "F3F0E6"))
            let accentHex = scheme == .dark ? BrandPalette.accentDark : BrandPalette.accentLight
            let accent = try #require(Color(hex: accentHex))
            let accentLabel = try #require(Color(hex: ContrastRatio.labelHex(onFill: accentHex)))
            let surface = try #require(Color(hex: scheme == .dark ? "282D2A" : "FFFFFF"))
            let rows = stride(from: 0, to: items.count, by: 4).map { start in
                Array(items[start..<min(start + 4, items.count)])
            }
            let grid = VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                    HStack(spacing: 14) {
                        ForEach(Array(row.enumerated()), id: \.element.id) { colIdx, item in
                            let idx = rowIdx * 4 + colIdx
                            ClipboardCard(
                                item: item,
                                isFocused: idx == 0,
                                shortcutNumber: idx < 9 ? idx + 1 : nil,
                                previewsAllowed: true,
                                mayFetchPreview: { false },
                                canRevealHidden: true,
                                isPinned: item.isPinned,
                                detectedLanguage: item.detectedLanguage
                            )
                            .frame(width: 200, height: 180)
                        }
                    }
                }
            }
            .padding(20)
            .background(ground)
            .defaultAppStorage(AppDefaults.store)
            .environment(\.pestoAccent, accent)
            .environment(\.pestoAccentLabel, accentLabel)
            .environment(\.pestoSurface, surface)
            .environment(\.shelfDrawsGlass, false)
            .preferredColorScheme(scheme)
            .modelContainer(container)

            let size = CGSize(width: 4 * 200 + 3 * 14 + 40, height: 5 * 180 + 4 * 14 + 40)
            let controller = NSHostingController(rootView: grid)
            controller.view.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            controller.view.frame = NSRect(origin: .zero, size: size)
            controller.view.layoutSubtreeIfNeeded()
            guard let rep = controller.view.bitmapImageRepForCachingDisplay(in: controller.view.bounds) else {
                Issue.record("Failed to allocate bitmap rep")
                return
            }
            controller.view.cacheDisplay(in: controller.view.bounds, to: rep)
            let png = try #require(rep.representation(using: .png, properties: [:]))
            let outURL = URL(fileURLWithPath: dir).appendingPathComponent("mac-cards-after-\(suffix).png")
            try png.write(to: outURL)
        }
    }

    private struct ShowcaseSeed {
        let type: ClipboardType
        let text: String
        let app: String
        let bundle: String
        var colorHex: String?
        var lang: String?
        var sensitivity: SensitivityCategory?
        var masked: String?
        var pinned = false
        var hint: EntityCardSpecimen?
    }

    private static func makeShowcaseItems(in ctx: ModelContext, now: Date) -> [ClipboardItem] {
        (textAndCodeSeeds + richAndEntitySeeds).map { seed in
            let item = ClipboardItem(
                timestamp: now.addingTimeInterval(-180), type: seed.type, sourceBundleID: seed.bundle,
                sourceAppName: seed.app, sourceDominantColorHex: seed.colorHex, previewText: seed.masked ?? seed.text,
                sensitivity: seed.sensitivity, sensitivityMaskedPreview: seed.masked, contentHash: UUID().uuidString,
                byteSize: seed.text.utf8.count, deviceID: "showcase", sequenceNumber: 1, isPinned: seed.pinned
            )
            item.detectedLanguage = seed.lang
            if let hint = seed.hint { item.updateMetadata { $0.entityHint = hint } }
            ctx.insert(item)
            return item
        }
    }

    private static var textAndCodeSeeds: [ShowcaseSeed] {
        [
            .init(type: .text, text: "\u{2014}", app: "Notes", bundle: "com.apple.Notes", colorHex: "F5C518"),
            .init(type: .text, text: "🎉🚀✨", app: "Messages", bundle: "com.apple.MobileSMS", colorHex: "34C759"),
            .init(
                type: .text, text: "Design Review\nThu 3:00 PM · Room 4B",
                app: "Notes", bundle: "com.apple.Notes", colorHex: "F5C518"
            ),
            .init(type: .text, text: "v2.4.1", app: "Terminal", bundle: "com.apple.Terminal", colorHex: "555555"),
            .init(
                type: .text,
                text: "## Release Checklist\n- [x] Fix **broken** symbols\n"
                    + "- [ ] Ship `CardSpecimen`\n> Calm typography wins",
                app: "Obsidian", bundle: "md.obsidian", colorHex: "7C3AED"
            ),
            .init(
                type: .code,
                text: #"{"theme":"basil","fps":60,"encrypted":true,"#
                    + #""specimens":12,"version":"1.14","zeroNetwork":true}"#,
                app: "VS Code", bundle: "com.microsoft.VSCode", colorHex: "007ACC", lang: "json"
            ),
            .init(
                type: .code, text: "$ git push origin feat/mac-card-specimens",
                app: "Terminal", bundle: "com.apple.Terminal", colorHex: "333333", lang: "bash"
            ),
            .init(
                type: .code,
                text: "@@ -42,4 +42,5 @@\n- let ink = Color.gray\n+ let ink = CardInk.forFill(fill)\n  return ink",
                app: "Xcode", bundle: "com.apple.dt.Xcode", colorHex: "157EFB", lang: "diff"
            ),
            .init(
                type: .code,
                text: "Fatal error: Index out of range\nat CardSpecimen.swift:84\nat ClipboardCard.swift:212",
                app: "Xcode", bundle: "com.apple.dt.Xcode", colorHex: "157EFB", lang: "swift"
            ),
            .init(
                type: .code,
                text: "func greet(_ name: String) -> String {\n    // Calm 3-tone syntax\n"
                    + "    return \"Hello, \\(name)\"\n}",
                app: "Xcode", bundle: "com.apple.dt.Xcode", colorHex: "157EFB", lang: "swift"
            )
        ]
    }

    private static var richAndEntitySeeds: [ShowcaseSeed] {
        let snippet = #"Hi {{input:Guest}}, choose {{choice:Day options="Fri|Sat"}} on {{date}}"#
            + "{{optional:PS}} (cc team){{/optional}}"
        let eventHint = EntityCardSpecimen.eventDate(
            monthShort: "MAY", dayNumber: "14", weekdayShort: "Thu",
            timeText: "3:30 PM", title: "Dentist appointment"
        )
        return [
            .init(
                type: .url, text: "https://github.com/MichaelRo/copypesto/pull/525",
                app: "Safari", bundle: "com.apple.Safari", colorHex: "007AFF"
            ),
            .init(
                type: .url, text: "http://localhost:5173/preview/cards",
                app: "Arc", bundle: "company.thebrowser.Browser", colorHex: "5856D6"
            ),
            .init(
                type: .color,
                text: "rgba(82, 157, 110, 0.4)",
                app: "Figma",
                bundle: "com.figma.Desktop",
                colorHex: "A259FF"
            ),
            .init(
                type: .file, text: "file:///Users/demo/Documents/Q4-Roadmap-Final-v3.pdf",
                app: "Finder", bundle: "com.apple.finder", colorHex: "0A84FF"
            ),
            .init(type: .text, text: snippet, app: "Mail", bundle: "com.apple.mail", colorHex: "007AFF", pinned: true),
            .init(type: .text, text: "orders@copypesto.net", app: "Mail", bundle: "com.apple.mail", colorHex: "007AFF"),
            .init(
                type: .text,
                text: "1Z999AA10123456784",
                app: "Safari",
                bundle: "com.apple.Safari",
                colorHex: "007AFF"
            ),
            .init(
                type: .text, text: "Dentist appointment May 14 at 3:30 PM",
                app: "Calendar", bundle: "com.apple.iCal", colorHex: "FF3B30", hint: eventHint
            ),
            .init(type: .text, text: "37.7749, -122.4194", app: "Maps", bundle: "com.apple.Maps", colorHex: "34C759"),
            .init(
                type: .text, text: "•••• •••• •••• 4242", app: "1Password", bundle: "com.1password.1password",
                sensitivity: .creditCard, masked: "•••• •••• •••• 4242"
            )
        ]
    }
}
