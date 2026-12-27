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
        let samples = ["rgba(20, 30, 40, 0.25)", "rgba(82, 157, 110, 0.4)", "rgba(240, 240, 240, 0.25)"]
        for raw in samples {
            let fill = try #require(ColorLiteralParser.color(fromWholeString: raw))
            let opaqueHex = String(fill.opaqueHexString.dropFirst())
            for dark in [false, true] {
                let ink = ClipboardCard.colorCardInk(for: fill, backdropIsDark: dark)
                let inkHex = ink == .white ? "FFFFFF" : "000000"
                #expect(ContrastRatio.between(inkHex, opaqueHex) >= 4.5)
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
        #expect(ClipboardCard(item: emailItem).specimen == .entity(.email(local: "orders", domain: "copypesto.net")))
        #expect(ClipboardCard(item: emailItem, isPrivacyBlurred: true).specimen == .standard)

        let ipItem = ClipboardItem(
            type: .text, previewText: "10.0.0.42/24", contentHash: "ip1", byteSize: 12,
            deviceID: "d", sequenceNumber: 2
        )
        #expect(ClipboardCard(item: ipItem).specimen == .shortText(.ipAddress(address: "10.0.0.42", suffix: "/24")))

        let tsvItem = ClipboardItem(
            type: .text, previewText: "Name\tPrice\nBasil\t$4.50\nNuts\t$12.00", contentHash: "t1", byteSize: 36,
            deviceID: "d", sequenceNumber: 3
        )
        if case let .table(table) = ClipboardCard(item: tsvItem).specimen {
            #expect(table.headers == ["Name", "Price"])
            #expect(table.rows.count == 2)
        } else {
            Issue.record("Expected tabular specimen")
        }

        let secretItem = ClipboardItem(
            type: .text, previewText: "•••• 4242", sensitivity: .creditCard,
            sensitivityMaskedPreview: "•••• 4242", contentHash: "s1", byteSize: 16,
            deviceID: "d", sequenceNumber: 4
        )
        #expect(ClipboardCard(item: secretItem).specimen == .standard)
    }

    @Test("renders 20-card Light and Dark specimen contact sheets when PESTO_RENDER_SHOWCASE_DIR is set")
    func whenShowcaseEnvSet_thenRendersLightAndDarkSheets() throws {
        guard let dir = ProcessInfo.processInfo.environment["PESTO_RENDER_SHOWCASE_DIR"], !dir.isEmpty else {
            return
        }
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let now = Date()
        let items = Self.makeShowcaseItems(in: context, now: now)
        try Self.renderContactSheet(items: items, container: container, dir: dir, prefix: "mac-cards-after")

        let pass2Entries = Self.makePass2ShowcaseEntries(in: context, now: now)
        let blurredIndices = Set(pass2Entries.enumerated().compactMap { $0.element.isPrivacyBlurred ? $0.offset : nil })
        try Self.renderContactSheet(
            items: pass2Entries.map(\.item),
            container: container,
            dir: dir,
            prefix: "mac-cards-pass2",
            privacyBlurredIndices: blurredIndices
        )
    }

    private static func renderContactSheet(
        items: [ClipboardItem],
        container: ModelContainer,
        dir: String,
        prefix: String,
        privacyBlurredIndices: Set<Int> = []
    ) throws {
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
                            Self.showcaseCard(item: item, index: idx, isBlurred: privacyBlurredIndices.contains(idx))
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

            let rowCount = rows.count
            let size = CGSize(width: 4 * 200 + 3 * 14 + 40, height: rowCount * 180 + max(0, rowCount - 1) * 14 + 40)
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
            let outURL = URL(fileURLWithPath: dir).appendingPathComponent("\(prefix)-\(suffix).png")
            try png.write(to: outURL)
        }
    }

    private static func showcaseCard(item: ClipboardItem, index: Int, isBlurred: Bool) -> some View {
        ClipboardCard(
            item: item,
            isFocused: index == 0,
            shortcutNumber: index < 9 ? index + 1 : nil,
            isPrivacyBlurred: isBlurred,
            previewsAllowed: true,
            mayFetchPreview: { false },
            canRevealHidden: true,
            isPinned: item.isPinned,
            detectedLanguage: item.detectedLanguage
        )
        .frame(width: 200, height: 180)
    }
}

private extension CardSpecimenViewTests {
    struct Pass2Entry {
        let item: ClipboardItem
        var isPrivacyBlurred = false
    }

    struct ShowcaseSeed {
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
        var ogTitle: String?
        var ogSite: String?
        var isPrivacyBlurred = false
    }

    static func insertItem(_ seed: ShowcaseSeed, in ctx: ModelContext, now: Date, device: String) -> ClipboardItem {
        let item = ClipboardItem(
            timestamp: now.addingTimeInterval(-180), type: seed.type, sourceBundleID: seed.bundle,
            sourceAppName: seed.app, sourceDominantColorHex: seed.colorHex, previewText: seed.masked ?? seed.text,
            sensitivity: seed.sensitivity, sensitivityMaskedPreview: seed.masked, contentHash: UUID().uuidString,
            byteSize: seed.text.utf8.count, deviceID: device, sequenceNumber: 1, isPinned: seed.pinned
        )
        item.detectedLanguage = seed.lang
        if seed.ogTitle != nil || seed.ogSite != nil {
            item.updateMetadata {
                $0.ogTitle = seed.ogTitle
                $0.ogSiteName = seed.ogSite
            }
        }
        if let hint = seed.hint { item.updateMetadata { $0.entityHint = hint } }
        ctx.insert(item)
        return item
    }

    static func makePass2ShowcaseEntries(in ctx: ModelContext, now: Date) -> [Pass2Entry] {
        (pass2TextAndTableSeeds + pass2DevAndSecretSeeds).map { seed in
            Pass2Entry(
                item: insertItem(seed, in: ctx, now: now, device: "showcase-p2"),
                isPrivacyBlurred: seed.isPrivacyBlurred
            )
        }
    }

    static var pass2TextAndTableSeeds: [ShowcaseSeed] {
        let email = "Hi Dana,\n\nFollowing up on the invoice from October. "
            + "Could you confirm the PO number and net-30 terms?\n\nBest,\nSam"
        let tsv = "Ingredient\tQty\tPrice\nFresh basil\t2\t$4.50\n"
            + "Pine nuts\t1\t$12.00\nPecorino\t1\t$9.50\nOlive oil\t1\t$18.50"
        return [
            ShowcaseSeed(
                type: .text,
                text: "Gate B7",
                app: "Messages",
                bundle: "com.apple.MobileSMS",
                colorHex: "34C759"
            ),
            ShowcaseSeed(
                type: .text, text: "Toast the pine nuts gently until golden",
                app: "Notes", bundle: "com.apple.Notes", colorHex: "F5C518"
            ),
            ShowcaseSeed(type: .text, text: email, app: "Mail", bundle: "com.apple.mail", colorHex: "007AFF"),
            ShowcaseSeed(
                type: .text, text: "שלום מיכאל, ניפגש בשעה 18:00 ליד הנמל",
                app: "Messages", bundle: "com.apple.MobileSMS", colorHex: "34C759"
            ),
            ShowcaseSeed(
                type: .text,
                text: "482 910",
                app: "Messages",
                bundle: "com.apple.MobileSMS",
                colorHex: "34C759"
            ),
            ShowcaseSeed(type: .text, text: tsv, app: "Numbers", bundle: "com.apple.iWork.Numbers", colorHex: "34C759"),
            ShowcaseSeed(
                type: .url, text: "https://us02web.zoom.us/j/84219304412?pwd=HIDDEN",
                app: "Calendar", bundle: "com.apple.iCal", colorHex: "FF3B30"
            ),
            ShowcaseSeed(
                type: .url, text: "https://acme.atlassian.net/browse/PES-214",
                app: "Safari", bundle: "com.apple.Safari", colorHex: "007AFF"
            )
        ]
    }

    static var pass2DevAndSecretSeeds: [ShowcaseSeed] {
        let curl = "curl -X POST https://api.copypesto.net/v1/clips \\\n"
            + "  -H \"Content-Type: application/json\" \\\n"
            + "  -H \"X-Client: mac\" \\\n  -d '{\"ok\":true}'"
        let files = "file:///Users/demo/Documents/Spec-v2.pdf\n"
            + "file:///Users/demo/Documents/Budget.xlsx\n"
            + "file:///Users/demo/Documents/Notes.md"
        let ghMask = "ghp_•••• (GitHub PAT, 36 characters hidden)"
        return [
            ShowcaseSeed(
                type: .code, text: curl, app: "Terminal", bundle: "com.apple.Terminal",
                colorHex: "333333", lang: "bash"
            ),
            ShowcaseSeed(
                type: .text,
                text: "10.0.0.42/24",
                app: "Terminal",
                bundle: "com.apple.Terminal",
                colorHex: "333333"
            ),
            ShowcaseSeed(
                type: .text, text: "550e8400-e29b-41d4-a716-446655440000",
                app: "Xcode", bundle: "com.apple.dt.Xcode", colorHex: "157EFB"
            ),
            ShowcaseSeed(
                type: .url, text: "https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT?si=TRACK",
                app: "Safari", bundle: "com.apple.Safari", colorHex: "1DB954"
            ),
            ShowcaseSeed(type: .file, text: files, app: "Finder", bundle: "com.apple.finder", colorHex: "0A84FF"),
            ShowcaseSeed(
                type: .url, text: "https://copypesto.net/guide/sync",
                app: "Safari", bundle: "com.apple.Safari", colorHex: "007AFF",
                ogTitle: "Sync Across Devices", ogSite: "copypesto.net"
            ),
            ShowcaseSeed(
                type: .text, text: "Private board notes", app: "Notes", bundle: "com.apple.Notes",
                colorHex: "F5C518", isPrivacyBlurred: true
            ),
            ShowcaseSeed(
                type: .text, text: "•••-••-••••", app: "Preview", bundle: "com.apple.Preview",
                sensitivity: .ssn, masked: "•••-••-••••"
            ),
            ShowcaseSeed(
                type: .text, text: ghMask, app: "Terminal", bundle: "com.apple.Terminal",
                colorHex: "333333", sensitivity: .oauthToken, masked: ghMask
            ),
            ShowcaseSeed(
                type: .text, text: "•••• (248 characters hidden)", app: "Terminal", bundle: "com.apple.Terminal",
                colorHex: "333333", sensitivity: .jwt, masked: "•••• (248 characters hidden)"
            ),
            ShowcaseSeed(
                type: .text, text: "•••• (1675 characters hidden)", app: "Terminal", bundle: "com.apple.Terminal",
                colorHex: "333333", sensitivity: .privateKey, masked: "•••• (1675 characters hidden)"
            ),
            ShowcaseSeed(
                type: .text, text: "••••", app: "Safari", bundle: "com.apple.Safari",
                colorHex: "007AFF", sensitivity: .password, masked: "••••"
            )
        ]
    }

    static func makeShowcaseItems(in ctx: ModelContext, now: Date) -> [ClipboardItem] {
        (textAndCodeSeeds + richAndEntitySeeds).map { insertItem($0, in: ctx, now: now, device: "showcase") }
    }

    static var textAndCodeSeeds: [ShowcaseSeed] {
        [
            ShowcaseSeed(type: .text, text: "\u{2014}", app: "Notes", bundle: "com.apple.Notes", colorHex: "F5C518"),
            ShowcaseSeed(type: .text, text: "🎉🚀✨", app: "Messages", bundle: "com.apple.MobileSMS", colorHex: "34C759"),
            ShowcaseSeed(
                type: .text, text: "Design Review\nThu 3:00 PM · Room 4B",
                app: "Notes", bundle: "com.apple.Notes", colorHex: "F5C518"
            ),
            ShowcaseSeed(
                type: .text,
                text: "v2.4.1",
                app: "Terminal",
                bundle: "com.apple.Terminal",
                colorHex: "555555"
            ),
            ShowcaseSeed(
                type: .text,
                text: "## Release Checklist\n- [x] Fix **broken** symbols\n"
                    + "- [ ] Ship `CardSpecimen`\n> Calm typography wins",
                app: "Obsidian", bundle: "md.obsidian", colorHex: "7C3AED"
            ),
            ShowcaseSeed(
                type: .code,
                text: #"{"theme":"basil","fps":60,"encrypted":true,"#
                    + #""specimens":12,"version":"1.14","zeroNetwork":true}"#,
                app: "VS Code", bundle: "com.microsoft.VSCode", colorHex: "007ACC", lang: "json"
            ),
            ShowcaseSeed(
                type: .code, text: "$ git push origin feat/mac-card-specimens",
                app: "Terminal", bundle: "com.apple.Terminal", colorHex: "333333", lang: "bash"
            ),
            ShowcaseSeed(
                type: .code,
                text: "@@ -42,4 +42,5 @@\n- let ink = Color.gray\n+ let ink = CardInk.forFill(fill)\n  return ink",
                app: "Xcode", bundle: "com.apple.dt.Xcode", colorHex: "157EFB", lang: "diff"
            ),
            ShowcaseSeed(
                type: .code,
                text: "Fatal error: Index out of range\nat CardSpecimen.swift:84\nat ClipboardCard.swift:212",
                app: "Xcode", bundle: "com.apple.dt.Xcode", colorHex: "157EFB", lang: "swift"
            ),
            ShowcaseSeed(
                type: .code,
                text: "func greet(_ name: String) -> String {\n    // Calm 3-tone syntax\n"
                    + "    return \"Hello, \\(name)\"\n}",
                app: "Xcode", bundle: "com.apple.dt.Xcode", colorHex: "157EFB", lang: "swift"
            )
        ]
    }

    static var richAndEntitySeeds: [ShowcaseSeed] {
        let snippet = #"Hi {{input:Guest}}, choose {{choice:Day options="Fri|Sat"}} on {{date}}"#
            + "{{optional:PS}} (cc team){{/optional}}"
        let eventHint = EntityCardSpecimen.eventDate(
            monthShort: "MAY", dayNumber: "14", weekdayShort: "Thu",
            timeText: "3:30 PM", title: "Dentist appointment"
        )
        return [
            ShowcaseSeed(
                type: .url, text: "https://github.com/MichaelRo/copypesto/pull/525",
                app: "Safari", bundle: "com.apple.Safari", colorHex: "007AFF"
            ),
            ShowcaseSeed(
                type: .url, text: "http://localhost:5173/preview/cards",
                app: "Arc", bundle: "company.thebrowser.Browser", colorHex: "5856D6"
            ),
            ShowcaseSeed(
                type: .color, text: "rgba(82, 157, 110, 0.4)",
                app: "Figma", bundle: "com.figma.Desktop", colorHex: "A259FF"
            ),
            ShowcaseSeed(
                type: .file, text: "file:///Users/demo/Documents/Q4-Roadmap-Final-v3.pdf",
                app: "Finder", bundle: "com.apple.finder", colorHex: "0A84FF"
            ),
            ShowcaseSeed(
                type: .text,
                text: snippet,
                app: "Mail",
                bundle: "com.apple.mail",
                colorHex: "007AFF",
                pinned: true
            ),
            ShowcaseSeed(
                type: .text,
                text: "orders@copypesto.net",
                app: "Mail",
                bundle: "com.apple.mail",
                colorHex: "007AFF"
            ),
            ShowcaseSeed(
                type: .text, text: "1Z999AA10123456784",
                app: "Safari", bundle: "com.apple.Safari", colorHex: "007AFF"
            ),
            ShowcaseSeed(
                type: .text, text: "Dentist appointment May 14 at 3:30 PM",
                app: "Calendar", bundle: "com.apple.iCal", colorHex: "FF3B30", hint: eventHint
            ),
            ShowcaseSeed(
                type: .text,
                text: "37.7749, -122.4194",
                app: "Maps",
                bundle: "com.apple.Maps",
                colorHex: "34C759"
            ),
            ShowcaseSeed(
                type: .text, text: "•••• •••• •••• 4242", app: "1Password", bundle: "com.1password.1password",
                sensitivity: .creditCard, masked: "•••• •••• •••• 4242"
            )
        ]
    }
}
