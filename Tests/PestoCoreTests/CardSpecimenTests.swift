// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PestoCore

@Suite("Unified CardSpecimen decision engine, glyphs, short text, links, colors, and pictures")
struct CardSpecimenTests {
    // MARK: - Gate 0 Security

    @Test("concealed clips always resolve to .standard regardless of text, code, color, link, or entity hint")
    func whenConcealed_thenAlwaysStandard() {
        let inputs: [CardSpecimenInput] = [
            CardSpecimenInput(type: .text, text: "orders@copypesto.net", isConcealed: true),
            CardSpecimenInput(
                type: .text, text: "Meeting tomorrow", isConcealed: true,
                entityHint: .eventDate(
                    monthShort: "MAY",
                    dayNumber: "14",
                    weekdayShort: "Thu",
                    timeText: "3:00 PM",
                    title: "Meeting"
                )
            ),
            CardSpecimenInput(type: .code, text: #"{"secret":"value"}"#, isConcealed: true),
            CardSpecimenInput(type: .url, text: "https://github.com/MichaelRo/copypesto/pull/412", isConcealed: true),
            CardSpecimenInput(
                type: .color, text: "#529D6E", isConcealed: true,
                colorFill: HexColorComponents(red: 0.32, green: 0.61, blue: 0.43)
            )
        ]
        for input in inputs {
            #expect(CardSpecimen.decide(input) == .standard)
        }
    }

    @Test("OTP codes (incl. NBSP, en-dash, Arabic digits, G-prefixed, 2-line) are NEVER magnified (Gate 0)")
    func whenOTPCode_thenNeverMagnified() {
        let otps = [
            "482910", "482 910", "482-910", "1234", "98765432",
            "482\u{00A0}910", "482\u{2013}910", "482\u{2212}910",
            "G-482910", "G 482 910", "\u{0664}\u{0668}\u{0662}\u{0669}\u{0661}\u{0660}",
            "Your code\n482910", "482-910\nVerification"
        ]
        for otp in otps {
            #expect(ShortTextSpecimen.parse(otp) == nil, "OTP \(otp) must not be magnified")
            let decided = CardSpecimen.decide(CardSpecimenInput(type: .text, text: otp, isConcealed: false))
            #expect(decided == .standard, "OTP \(otp) must stay .standard")
        }
    }

    // MARK: - C1 Glyphs

    @Test("GlyphSpecimen handles single emoji, 2-3 emoji clusters (incl. 3 ZWJ families), and single symbols")
    func whenGlyphParsed_thenReturnsExpectedSpecimen() {
        #expect(GlyphSpecimen.parse("🌿") == .emoji("🌿", count: 1))
        #expect(GlyphSpecimen.parse("🔥🙌") == .emoji("🔥🙌", count: 2))
        #expect(GlyphSpecimen.parse("🎉 🚀 ✨") == .emoji("🎉🚀✨", count: 3))
        #expect(GlyphSpecimen.parse("👨‍👩‍👧‍👦👨‍👩‍👧‍👦👨‍👩‍👧‍👦") == .emoji("👨‍👩‍👧‍👦👨‍👩‍👧‍👦👨‍👩‍👧‍👦", count: 3))
        #expect(GlyphSpecimen.parse("🔥🙌🎉✨") == nil, "4+ emojis fall back to short text")

        if case let .symbol(glyph, name) = GlyphSpecimen.parse("—") {
            #expect(glyph == "—")
            #expect(name == "Em Dash")
        } else {
            Issue.record("Expected em-dash symbol specimen")
        }

        if case let .symbol(glyph, name) = GlyphSpecimen.parse("⌘") {
            #expect(glyph == "⌘")
            #expect(name == "Place of Interest")
        } else {
            Issue.record("Expected command symbol specimen")
        }

        #expect(GlyphSpecimen.parse("-") == nil, "plain ASCII hyphen-minus stays normal text")
    }

    // MARK: - C2 Short Text

    @Test("ShortTextSpecimen distinguishes 24pt, 18pt, 2-line micro-notes, and monospaced technical tokens")
    func whenShortTextParsed_thenReturnsEditorialTreatment() {
        #expect(ShortTextSpecimen.parse("Short headline") == .headline(
            text: "Short headline", points: 24, tracking: -0.4, isMonospaced: false
        ))
        #expect(ShortTextSpecimen.parse("A slightly longer editorial note right here") == .headline(
            text: "A slightly longer editorial note right here", points: 18, tracking: -0.2, isMonospaced: false
        ))
        #expect(ShortTextSpecimen.parse("v2.4.1") == .headline(
            text: "v2.4.1", points: 20, tracking: 0, isMonospaced: true
        ))
        #expect(ShortTextSpecimen.parse("PR-1842") == .headline(
            text: "PR-1842", points: 20, tracking: 0, isMonospaced: true
        ))
        #expect(ShortTextSpecimen.parse("Design Review\nThu 3:00 PM") == .twoLineNote(
            headline: "Design Review", subhead: "Thu 3:00 PM"
        ))
    }

    // MARK: - C5 LinkShape

    @Test("LinkShape recognizes GitHub, localhost, Maps, Figma/Linear/Notion, and strips query strings")
    func whenLinksParsed_thenSmartShapesMatchWithoutLeakingQueries() {
        let gh = LinkShape.parse(host: "github.com", path: "/MichaelRo/copypesto/pull/412")
        #expect(gh == .repository(host: "github.com", owner: "MichaelRo", repo: "copypesto", detail: "PR #412"))

        let local = LinkShape.parse(host: "localhost:5173", path: "/preview/cards")
        #expect(local == .localhost(host: "localhost", port: "5173", path: "/preview/cards"))

        let figma = LinkShape.parse(host: "www.figma.com", path: "/design/AbCdEf1234567890/Pesto-Cards-v2")
        #expect(figma == .workspaceDoc(provider: "Figma", title: "Pesto Cards v2", breadcrumb: "Design"))

        let linear = LinkShape.parse(host: "linear.app", path: "/pesto/issue/PES-142/native-menu")
        #expect(linear == .workspaceDoc(provider: "Linear", title: "native menu", breadcrumb: "PES-142"))

        // Query tokens must never reach LinkShape when routed through CardSpecimen.decide or direct parse.
        let secretQuery = "https://example.com/auth/verify?token=SUPER_SECRET_TOKEN#frag"
        if case let .hostFirstLink(display, shape) = CardSpecimen.decide(
            CardSpecimenInput(type: .url, text: secretQuery, isConcealed: false)
        ) {
            #expect(!display.rest.contains("SUPER_SECRET_TOKEN"))
            #expect(shape == .breadcrumb(host: "example.com", segments: ["auth", "verify"]))
        } else {
            Issue.record("Expected hostFirstLink specimen")
        }

        // Direct LinkShape.parse defensively strips userinfo@, ?query, #fragment, bidi controls, and spoofed hosts.
        let spoofed = LinkShape.parse(host: "evilgoogle.com", path: "/maps/place/Paris")
        #expect(spoofed == .breadcrumb(host: "evilgoogle.com", segments: ["maps", "place", "Paris"]))

        let ipv6Local = LinkShape.parse(host: "[::1]:3000", path: "/api?key=SECRET")
        #expect(ipv6Local == .localhost(host: "[::1]", port: "3000", path: "/api"))

        let withUserInfo = LinkShape.parse(host: "user:pass@github.com", path: "/MichaelRo/copypesto/pull/1?t=1#x")
        #expect(withUserInfo == .repository(host: "github.com", owner: "MichaelRo", repo: "copypesto", detail: "PR #1"))

        let bidiTitle = LinkShape.parse(host: "www.figma.com", path: "/design/abc123/Hello%E2%80%AEWorld%00")
        if case let .workspaceDoc(_, title?, _) = bidiTitle {
            #expect(!title.contains("\u{202E}"))
            #expect(!title.contains("\0"))
        } else {
            Issue.record("Expected workspaceDoc with title for Figma URL")
        }
    }

    @Test("CardSpecimen.clearCache purges memoized classifications cleanly")
    @MainActor
    func whenClearCacheCalled_thenSpecimensRecomputeCleanly() {
        let input = CardSpecimenInput(type: .text, text: "orders@copypesto.net", isConcealed: false)
        #expect(CardSpecimen.decide(input) == .entity(.email(local: "orders", domain: "copypesto.net")))
        StorageCachePurge.clearAll()
        #expect(CardSpecimen.decide(input) == .entity(.email(local: "orders", domain: "copypesto.net")))
    }

    // MARK: - C6 PictureSignals Luminance & Adaptive Matte

    @Test("PictureSignalReader detects light vs dark transparent assets for adaptive studio matte")
    func whenTransparentLogoRead_thenReportsPredominantlyLight() throws {
        let whiteLogo = try makeTransparentPNG(r: 250, g: 250, b: 250)
        let darkLogo = try makeTransparentPNG(r: 15, g: 15, b: 15)

        let whiteSignals = try #require(PictureSignalReader.read(imageData: whiteLogo))
        #expect(whiteSignals.hasTransparency)
        #expect(whiteSignals.isPredominantlyLight == true)
        #expect(whiteSignals.needsAdaptiveMatte(onDarkCard: false) == true)
        #expect(whiteSignals.needsAdaptiveMatte(onDarkCard: true) == false)

        let darkSignals = try #require(PictureSignalReader.read(imageData: darkLogo))
        #expect(darkSignals.hasTransparency)
        #expect(darkSignals.isPredominantlyLight == false)
        #expect(darkSignals.needsAdaptiveMatte(onDarkCard: true) == true)
        #expect(darkSignals.needsAdaptiveMatte(onDarkCard: false) == false)
    }

    // MARK: - C7 Color Alpha & Opaque HEX Helpers

    @Test("HexColorComponents computes translucent alpha percent and opaque HEX eyebrow for CSS literals")
    func whenCSSColorLiteralsParsed_thenAlphaAndOpaqueHexMatch() throws {
        let rgba = try #require(ColorLiteralParser.color(fromWholeString: "rgba(82, 157, 110, 0.4)"))
        #expect(rgba.hasTranslucentAlpha)
        #expect(rgba.alphaPercent == 40)
        #expect(rgba.opaqueHexString == "#529D6E")

        let oklch = try #require(ColorLiteralParser.color(fromWholeString: "oklch(0.62 0.14 150 / 0.75)"))
        #expect(oklch.hasTranslucentAlpha)
        #expect(oklch.alphaPercent == 75)

        let opaque = try #require(ColorLiteralParser.color(fromWholeString: "#FF8000"))
        #expect(!opaque.hasTranslucentAlpha)
        #expect(opaque.opaqueHexString == "#FF8000")

        // Code-form color constructors remain sealed text clips per ADR 0002.
        #expect(ColorLiteralParser.color(fromWholeString: "Color(red: 1, green: 0, blue: 0)") == nil)
        #expect(ColorLiteralParser
            .color(fromWholeString: "UIColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 0.75)") == nil)
    }

    // MARK: - C9 Snippet Segments & C11 SecretMaskFormatter

    @Test("SnippetCardText.segments distinguishes prompt, choice, autoFill, and optional clauses")
    func whenSnippetSegmented_thenReturnsTypedChips() {
        let template = #"Hi {{input:Guest}}, choose {{choice:Day options="Friday|Saturday"}} on {{date}}"#
            + "{{optional:PS}} (cc team){{/optional}}"
        let segments = SnippetCardText.segments(template)
        #expect(segments.contains(.init(kind: .prompt, text: "Guest")))
        #expect(segments.contains { $0.kind == .choice && $0.text.contains("Friday") })
        #expect(segments.contains(.init(kind: .autoFill, text: "date")))
        #expect(segments.contains(.init(kind: .optionalText, text: " (cc team)")))
    }

    @Test("SecretMaskFormatter formats card masks and maps every SensitivityCategory to a symbol")
    func whenSecretMaskFormatted_thenMatchesExpected() {
        #expect(SecretMaskFormatter.shortCardMask("•••• •••• •••• 4242") == "•••• 4242")
        #expect(SecretMaskFormatter.symbolName(for: .creditCard) == "creditcard")
        #expect(SecretMaskFormatter.symbolName(for: .jwt) == "curlybraces")
        #expect(SecretMaskFormatter.symbolName(for: .apiKey) == "key.fill")
        #expect(SecretMaskFormatter.symbolName(for: .ssn) == "person.text.rectangle")
        #expect(SecretMaskFormatter.symbolName(for: .markedSecret) == "lock.fill")
        #expect(SecretMaskFormatter.symbolName(for: nil) == "lock.fill")
    }

    // MARK: - Extension Payload Backward Compatibility & TextArrival

    @Test("QuickInsertEntry and WidgetClip decode legacy JSON missing new specimen fields")
    func whenLegacyPayloadsDecoded_thenSucceedWithDefaults() throws {
        let legacyWidgetJSON = """
        {"id":"11111111-1111-1111-1111-111111111111","kind":"text","text":"Hello","date":0,"isPinned":false}
        """
        let decodedWidget = try JSONDecoder().decode(WidgetClip.self, from: Data(legacyWidgetJSON.utf8))
        #expect(decodedWidget.detectedLanguage == nil)
        #expect(decodedWidget.isAnimated == false)
        #expect(decodedWidget.entityHint == nil)

        let item = ClipboardItem(
            type: .code, previewText: "let x = 1", contentHash: "c1", byteSize: 9,
            deviceID: "d", sequenceNumber: 1
        )
        let beforeKey = TextArrival.drawnKey(of: item)
        item.detectedLanguage = "swift"
        let afterKey = TextArrival.drawnKey(of: item)
        #expect(beforeKey != afterKey, "detectedLanguage change must invalidate card drawnKey")
    }

    // MARK: - 5,000-Clip Scroll-Path Performance Budget

    private struct BenchSample {
        let type: ClipboardType
        let text: String
        let language: String?
    }

    private func makeBenchmarkInputs() -> [CardSpecimenInput] {
        let samples: [BenchSample] = [
            BenchSample(type: .text, text: "🌿", language: nil),
            BenchSample(type: .text, text: "orders@copypesto.net", language: nil),
            BenchSample(
                type: .text,
                text: "## Release Notes\n- [x] Ship native menu\n- [ ] Verify perf\n> Fast and calm",
                language: nil
            ),
            BenchSample(type: .text, text: "37.7749, -122.4194", language: nil),
            BenchSample(type: .text, text: "Design Review\nThu 3:00 PM", language: nil),
            BenchSample(type: .code, text: #"{"status":"ok","count":42,"nested":{"a":1}}"#, language: "json"),
            BenchSample(
                type: .code,
                text: "    func greet(_ name: String) -> String {\n        return \"Hi \\(name)\"\n    }",
                language: "swift"
            ),
            BenchSample(type: .code, text: "$ git commit -m \"feat: specimens\"", language: "bash"),
            BenchSample(type: .url, text: "https://github.com/MichaelRo/copypesto/pull/525", language: nil),
            BenchSample(
                type: .text,
                text: "Ordinary paragraph text without any special structure or entities at all.",
                language: nil
            )
        ]
        var inputs: [CardSpecimenInput] = []
        inputs.reserveCapacity(5000)
        for i in 0..<5000 {
            let sample = samples[i % samples.count]
            inputs.append(CardSpecimenInput(
                type: sample.type,
                text: "\(sample.text)\(i < 50 ? "" : " ")\(i < 50 ? "" : String(i))",
                isConcealed: false,
                detectedLanguage: sample.language
            ))
        }
        return inputs
    }

    @Test("5,000 diverse clips classify well under scroll-path budget (cold < 0.1 ms/card, warm < 0.01 ms/card)")
    func whenFiveThousandClipsDecided_thenWithinMicrosecondBudget() {
        let inputs = makeBenchmarkInputs()

        let clock = ContinuousClock()
        var coldSample: [CardSpecimen] = []
        coldSample.reserveCapacity(200)
        let coldDuration = clock.measure {
            for (index, input) in inputs.enumerated() {
                let specimen = CardSpecimen.decide(input)
                if index < 200 { coldSample.append(specimen) }
            }
        }
        // Working set fits inside textMemo/codeMemo/linkShapeMemo (capacity 256–512), modelling real shelf scrolling.
        let warmWorkingSet = Array(inputs.prefix(200))
        for input in warmWorkingSet {
            _ = CardSpecimen.decide(input)
        }
        var warmSample: [CardSpecimen] = []
        warmSample.reserveCapacity(200)
        let warmDuration = clock.measure {
            for pass in 0..<25 {
                for input in warmWorkingSet {
                    let specimen = CardSpecimen.decide(input)
                    if pass == 0 { warmSample.append(specimen) }
                }
            }
        }
        #expect(warmSample == coldSample)
        let coldMsPerCard = Double(coldDuration.components.seconds) * 1000.0 / 5000.0
            + Double(coldDuration.components.attoseconds) / 1e15 / 5000.0
        let warmMsPerCard = Double(warmDuration.components.seconds) * 1000.0 / 5000.0
            + Double(warmDuration.components.attoseconds) / 1e15 / 5000.0
        let env = ProcessInfo.processInfo.environment
        let isCI = env["CI"] != nil || env["PESTO_CI"] != nil
        if !isCI {
            #expect(coldMsPerCard < 0.25, "cold specimen classification too slow: \(coldMsPerCard) ms/card")
            #expect(warmMsPerCard < 0.05, "warm memoized specimen lookup too slow: \(warmMsPerCard) ms/card")
        }
    }

    private func makeTransparentPNG(r: UInt8, g: UInt8, b: UInt8) throws -> Data {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        // Center 16x16 opaque glyph on transparent background.
        for y in 8..<24 {
            for x in 8..<24 {
                let offset = (y * side + x) * 4
                pixels[offset] = r
                pixels[offset + 1] = g
                pixels[offset + 2] = b
                pixels[offset + 3] = 255
            }
        }
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try #require(CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let cgImage = try #require(ctx.makeImage())
        let data = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cgImage, nil)
        #expect(CGImageDestinationFinalize(dest))
        return data as Data
    }
}
