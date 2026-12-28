// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import SwiftUI
import Testing
import UIKit
import WidgetKit
@testable import PestoCore
@testable import PestoMobile

@Suite("iOS card specimen palette contrast and visual showcase")
@MainActor
struct CardSpecimenShowcaseTests {
    @Test("MobileCardSpecimenPalette syntax and diff colors meet WCAG AA (>= 4.5:1) across all themes")
    func whenCheckedAcrossThemes_thenMobileSyntaxAndDiffColorsMeetWCAGAA() {
        for theme in AppTheme.allCases {
            for dark in [false, true] {
                let ground = theme.cardHex(dark: dark)
                #expect(ContrastRatio.between(MobileCardSpecimenPalette.stringHex(dark: dark), ground) >= 4.5)
                #expect(
                    ContrastRatio.between(
                        MobileCardSpecimenPalette.commentHex(dark: dark, increaseContrast: false), ground
                    ) >= 4.5
                )
                #expect(
                    ContrastRatio.between(
                        MobileCardSpecimenPalette.commentHex(dark: dark, increaseContrast: true), ground
                    ) >= 7.0
                )
                #expect(ContrastRatio.between(MobileCardSpecimenPalette.diffAddedHex(dark: dark), ground) >= 4.5)
                #expect(ContrastRatio.between(MobileCardSpecimenPalette.diffRemovedHex(dark: dark), ground) >= 4.5)
            }
        }
    }

    @Test("renders iOS card specimens, AX5, RTL, Keyboard, and Widget sheets when PESTO_RENDER_IOS_SHOWCASE_DIR is set")
    func whenShowcaseEnvSet_thenRendersMobileVisualProofs() throws {
        guard let dir = ProcessInfo.processInfo.environment["PESTO_RENDER_IOS_SHOWCASE_DIR"], !dir.isEmpty else {
            return
        }
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        let items = Self.makeShowcaseItems(in: context, now: now)
        try Self.renderGrid(items: items, dir: dir, prefix: "ios-cards-after", now: now)
        try Self.renderAX5Sheet(items: Array(items.prefix(8)), dir: dir, now: now)
        try Self.renderRTLSheet(in: context, dir: dir, now: now)
        try Self.renderKeyboardAndWidgetSheet(dir: dir, now: now)
        try Self.renderTintedWidgetComparison(dir: dir, now: now)
    }
}

private extension CardSpecimenShowcaseTests {
    struct Seed {
        let type: ClipboardType
        let text: String
        let app: String
        let colorHex: String?
        let language: String?
        let sensitivity: SensitivityCategory?
        let masked: String?
        let isTemplate: Bool
        let fileURL: String?

        init(
            type: ClipboardType, text: String, app: String, colorHex: String? = nil,
            language: String? = nil, sensitivity: SensitivityCategory? = nil, masked: String? = nil,
            isTemplate: Bool = false, fileURL: String? = nil
        ) {
            self.type = type
            self.text = text
            self.app = app
            self.colorHex = colorHex
            self.language = language
            self.sensitivity = sensitivity
            self.masked = masked
            self.isTemplate = isTemplate
            self.fileURL = fileURL
        }
    }

    static var showcaseSeeds: [Seed] {
        let ghMask = "ghp_•••• (GitHub PAT, 36 characters hidden)"
        return [
            Seed(type: .text, text: "\u{2014}", app: "Notes", colorHex: "F5C518"),
            Seed(type: .text, text: "🎉🚀✨", app: "Messages", colorHex: "34C759"),
            Seed(type: .text, text: "Gate B7", app: "Messages", colorHex: "34C759"),
            Seed(type: .text, text: "Design Review\nThu 3:00 PM · Room 4B", app: "Notes", colorHex: "F5C518"),
            Seed(
                type: .text,
                text: "Ingredient\tQty\tPrice\nFresh basil\t2\t$4.50\nPine nuts\t1\t$12.00",
                app: "Numbers"
            ),
            Seed(type: .text, text: "# Release Notes\n- [x] Ship Pass 2\n- [ ] Measure perf", app: "Notes"),
            Seed(
                type: .code,
                text: "{\"model\":\"pesto\",\"fps\":60,\"encrypted\":true}",
                app: "Terminal",
                language: "json"
            ),
            Seed(
                type: .code,
                text: "curl -X POST https://api.copypesto.net/v1/clips -H 'Content-Type: application/json' -d '{}'",
                app: "Terminal", language: "bash"
            ),
            Seed(
                type: .url,
                text: "https://github.com/MichaelRo/copypesto/pull/520",
                app: "Safari",
                colorHex: "007AFF"
            ),
            Seed(
                type: .url,
                text: "https://us02web.zoom.us/j/84219304412?pwd=secret",
                app: "Calendar",
                colorHex: "FF3B30"
            ),
            Seed(type: .url, text: "https://acme.atlassian.net/browse/PES-214", app: "Safari", colorHex: "007AFF"),
            Seed(
                type: .url,
                text: "https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT",
                app: "Safari",
                colorHex: "007AFF"
            ),
            Seed(type: .text, text: "10.0.0.42/24", app: "Terminal", colorHex: "333333"),
            Seed(type: .text, text: "550e8400-e29b-41d4-a716-446655440000", app: "Xcode", colorHex: "147EFB"),
            Seed(type: .text, text: "orders@copypesto.net", app: "Mail", colorHex: "007AFF"),
            Seed(type: .color, text: "rgba(46, 125, 79, 0.55)", app: "Figma", colorHex: "A259FF"),
            Seed(
                type: .text, text: "Hi {{input:Name}}, shipping {{choice:Day options=\"Thu|Fri\"}}.",
                app: "Mail", colorHex: "007AFF", isTemplate: true
            ),
            Seed(
                type: .file,
                text: "file:///tmp/Spec-v2.pdf\nfile:///tmp/Budget.xlsx\nfile:///tmp/Notes.md",
                app: "Files",
                colorHex: "007AFF"
            ),
            Seed(type: .text, text: ghMask, app: "Terminal", sensitivity: .oauthToken, masked: ghMask),
            Seed(
                type: .text, text: "•••• (248 characters hidden)", app: "Terminal",
                sensitivity: .jwt, masked: "•••• (248 characters hidden)"
            )
        ]
    }

    static func makeShowcaseItems(in ctx: ModelContext, now: Date) -> [ClipboardItem] {
        showcaseSeeds.enumerated().map { idx, seed in
            let item = ClipboardItem(
                type: seed.type,
                sourceAppName: seed.app,
                previewText: seed.text,
                sensitivity: seed.sensitivity,
                sensitivityMaskedPreview: seed.masked,
                contentHash: "ios-showcase-\(idx)",
                byteSize: seed.text.utf8.count,
                deviceID: "ios-showcase",
                sequenceNumber: Int64(idx + 1)
            )
            item.sourceDominantColorHex = seed.colorHex
            item.detectedLanguage = seed.language
            item.timestamp = now.addingTimeInterval(-180)
            item.isPinned = seed.isTemplate
            ctx.insert(item)
            return item
        }
    }

    static func renderGrid(
        items: [ClipboardItem],
        dir: String,
        prefix: String,
        now: Date
    ) throws {
        let columns = 2
        let cardWidth: CGFloat = 179
        let cardHeight = CardGridLayout.cardHeight(forWidth: cardWidth)
        let rows = stride(from: 0, to: items.count, by: columns)
            .map { Array(items[$0..<min($0 + columns, items.count)]) }
        for (scheme, suffix) in [(ColorScheme.light, "light"), (ColorScheme.dark, "dark")] {
            let ground = try #require(Color(hex: scheme == .dark ? "1C211E" : "F3F0E6"))
            let accent = try #require(Color(hex: scheme == .dark ? BrandPalette.accentDark : BrandPalette.accentLight))
            let surface = try #require(Color(hex: scheme == .dark ? "282D2A" : "FFFFFF"))
            let grid = VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 12) {
                        ForEach(row, id: \.id) { item in
                            Self.cardTile(
                                item: item,
                                width: cardWidth,
                                height: cardHeight,
                                surface: surface,
                                isDark: scheme == .dark
                            )
                        }
                    }
                }
            }
            .padding(16)
            .background(ground)
            .tint(accent)
            .environment(\.pestoAccent, accent)
            .environment(\.pestoSurface, surface)
            .environment(\.cardClock, now)
            .environment(MobileAppState())
            .preferredColorScheme(scheme)

            let size = CGSize(
                width: CGFloat(columns) * cardWidth + CGFloat(columns - 1) * 12 + 32,
                height: CGFloat(rows.count) * cardHeight + CGFloat(max(0, rows.count - 1)) * 12 + 32
            )
            try renderPNG(grid, size: size, dark: scheme == .dark, to: "\(dir)/\(prefix)-\(suffix).png")
        }
    }

    static func cardTile(
        item: ClipboardItem,
        width: CGFloat,
        height: CGFloat,
        surface: Color,
        isDark: Bool
    )
    -> some View {
        let face = PestoMobile.CardFace.decide(.init(
            type: item.type,
            text: item.gridPreview,
            isConcealed: item.sensitivity != nil,
            isSecret: item.sensitivity != nil,
            isTemplate: item.isTemplate,
            detectedLanguage: item.detectedLanguage,
            isDark: isDark
        ))
        return ClipCardFace(
            item: item, face: face, media: CardMediaState(), width: width,
            revision: ClipCard.Revision(item), inCollection: false
        )
        .frame(width: width, height: height)
        .background(surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(isDark ? 0.12 : 0.08), lineWidth: 0.75)
        )
    }

    static func renderAX5Sheet(items: [ClipboardItem], dir: String, now: Date) throws {
        let width: CGFloat = 179
        let height = CardGridLayout.cardHeight(forWidth: width)
        let rows = stride(from: 0, to: items.count, by: 2).map { Array(items[$0..<min($0 + 2, items.count)]) }
        let ground = try #require(Color(hex: "F3F0E6"))
        let accent = try #require(Color(hex: BrandPalette.accentLight))
        let grid = VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 12) {
                    ForEach(row, id: \.id) { item in
                        Self.cardTile(item: item, width: width, height: height, surface: .white, isDark: false)
                    }
                }
            }
        }
        .padding(16)
        .background(ground)
        .environment(\.pestoAccent, accent)
        .environment(\.pestoSurface, .white)
        .environment(\.cardClock, now)
        .environment(MobileAppState())
        .environment(\.dynamicTypeSize, .accessibility5)
        .preferredColorScheme(.light)

        let size = CGSize(
            width: 2 * width + 12 + 32,
            height: CGFloat(rows.count) * height + CGFloat(rows.count - 1) * 12 + 32
        )
        try renderPNG(grid, size: size, dark: false, to: "\(dir)/ios-cards-ax5-light.png")
    }

    static func renderRTLSheet(in ctx: ModelContext, dir: String, now: Date) throws {
        let seeds: [Seed] = [
            Seed(type: .text, text: "שלום מיכאל, ניפגש בשעה 18:00 ליד הנמל", app: "Messages", colorHex: "34C759"),
            Seed(type: .text, text: "10.0.0.42/24", app: "Terminal", colorHex: "333333"),
            Seed(type: .text, text: "פגישת עיצוב\nיום חמישי 15:00", app: "Notes", colorHex: "F5C518"),
            Seed(type: .code, text: "let pesto = blend(basil)", app: "Xcode", colorHex: "147EFB", language: "swift")
        ]
        let items = seeds.enumerated().map { idx, seed in
            let item = ClipboardItem(
                type: seed.type, sourceAppName: seed.app,
                previewText: seed.text,
                contentHash: "rtl-\(idx)", byteSize: seed.text.utf8.count,
                deviceID: "rtl", sequenceNumber: Int64(idx + 100)
            )
            item.sourceDominantColorHex = seed.colorHex
            item.detectedLanguage = seed.language
            item.timestamp = now.addingTimeInterval(-120)
            ctx.insert(item)
            return item
        }
        let width: CGFloat = 179
        let height = CardGridLayout.cardHeight(forWidth: width)
        let ground = try #require(Color(hex: "F3F0E6"))
        let accent = try #require(Color(hex: BrandPalette.accentLight))
        let grid = VStack(spacing: 12) {
            HStack(spacing: 12) {
                Self.cardTile(item: items[0], width: width, height: height, surface: .white, isDark: false)
                Self.cardTile(item: items[1], width: width, height: height, surface: .white, isDark: false)
            }
            HStack(spacing: 12) {
                Self.cardTile(item: items[2], width: width, height: height, surface: .white, isDark: false)
                Self.cardTile(item: items[3], width: width, height: height, surface: .white, isDark: false)
            }
        }
        .padding(16)
        .background(ground)
        .environment(\.pestoAccent, accent)
        .environment(\.pestoSurface, .white)
        .environment(\.cardClock, now)
        .environment(MobileAppState())
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.light)

        let size = CGSize(width: 2 * width + 12 + 32, height: 2 * height + 12 + 32)
        try renderPNG(grid, size: size, dark: false, to: "\(dir)/ios-cards-rtl-hebrew.png")
    }

    static func renderKeyboardAndWidgetSheet(dir: String, now: Date) throws {
        let entries = KeyboardPreviewSamples.entries(now: now)
        let ground = try #require(Color(hex: "F3F0E6"))
        let accent = try #require(Color(hex: BrandPalette.accentLight))
        let kbRows = stride(from: 0, to: entries.count, by: 2).map { Array(entries[$0..<min($0 + 2, entries.count)]) }
        let kbGrid = VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(kbRows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 10) {
                    ForEach(row, id: \.id) { entry in
                        QuickInsertCardFace(
                            entry: entry, size: CGSize(width: 170, height: 112), theme: .brand
                        )
                    }
                }
            }
        }
        .padding(16)
        .background(ground)
        .environment(\.pestoAccent, accent)
        .environment(\.pestoSurface, .white)
        .preferredColorScheme(.light)

        try renderPNG(
            kbGrid,
            size: CGSize(width: 2 * 170 + 10 + 32, height: 4 * 112 + 3 * 10 + 32),
            dark: false,
            to: "\(dir)/ios-keyboard-after-light.png"
        )
    }

    static func renderTintedWidgetComparison(dir: String, now: Date) throws {
        let colorClip = WidgetClip(
            id: UUID(),
            kind: .color,
            text: "#2F8B4C",
            colorHex: "2F8B4C",
            source: "Figma",
            date: now - 900
        )
        let wallpaper = LinearGradient(
            colors: [Color(red: 0.11, green: 0.16, blue: 0.15), Color(red: 0.07, green: 0.10, blue: 0.13)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        let tintedComparison = HStack(spacing: 16) {
            VStack(spacing: 8) {
                Text("Full Color")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                WidgetCardTile(
                    clip: colorClip,
                    now: now,
                    palette: WidgetPalette(theme: .brand, isDark: true),
                    isWholeWidget: false
                )
                .frame(width: 164, height: 164)
                .environment(\.widgetRenderingMode, .fullColor)
                .environment(\.colorScheme, .dark)
            }
            VStack(spacing: 8) {
                Text("Clear / Tinted")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                WidgetCardTile(
                    clip: colorClip,
                    now: now,
                    palette: WidgetPalette(theme: .brand, isDark: true),
                    isWholeWidget: false
                )
                .frame(width: 164, height: 164)
                .environment(\.widgetRenderingMode, .accented)
                .environment(\.colorScheme, .dark)
            }
        }
        .padding(20)
        .background(wallpaper)
        try renderPNG(
            tintedComparison,
            size: CGSize(width: 164 * 2 + 16 + 40, height: 164 + 26 + 40),
            dark: true,
            to: "\(dir)/ios-widget-tinted-color.png"
        )
    }

    static func renderPNG<V: View>(_ view: V, size: CGSize, dark: Bool, to path: String) throws {
        let host = UIHostingController(rootView: view)
        host.overrideUserInterfaceStyle = dark ? .dark : .light
        host.safeAreaRegions = []
        host.view.bounds = CGRect(origin: .zero, size: size)
        host.view.layoutIfNeeded()
        let data = UIGraphicsImageRenderer(size: size).pngData { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        try data.write(to: URL(fileURLWithPath: path))
    }
}
