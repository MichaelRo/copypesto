// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore
@testable import PestoExtensionCore

@Suite("v1.14.0 Core Security, Parser Hardening & Specimen Regression Tests")
struct V114HardeningAndSpecimensTests {
    // MARK: A1 — JSON depth guard across all parsers

    @Test("A1: 500-level nested JSON never crashes any Core parser")
    func whenDeeplyNestedJSONParsed_thenRejectedSafelyWithoutStackOverflow() throws {
        let deepArray = String(repeating: "[", count: 600) + "1" + String(repeating: "]", count: 600)
        let deepObject = String(repeating: "{\"a\":", count: 600) + "1" + String(repeating: "}", count: 600)
        let deepData = Data(deepArray.utf8)

        #expect(!JSONDepthGuard.isWithinLimit(deepArray))
        #expect(!JSONDepthGuard.isWithinLimit(deepObject))
        #expect(!JSONDepthGuard.isWithinLimit(deepData))
        #expect(throws: Error.self) { _ = try JSONDepthGuard.jsonObject(with: deepData) }

        // Strings containing brackets do not count toward container depth.
        let stringBrackets = "{\"v\":\"" + String(repeating: "[", count: 200) + "\"}"
        #expect(JSONDepthGuard.isWithinLimit(stringBrackets))

        // Every downstream Core parser rejects the deep payload cleanly.
        #expect(!JSONText.isJSONDocument(deepArray))
        #expect(!JSONText.isJSONDocument(deepObject))
        #expect(JSONDocument.formatted(deepArray) == nil)
        #expect(TextTransform.jsonMinify.apply(to: deepArray) == deepArray)
        #expect(CodeCardSpecimen.parse(deepArray, language: "json") != .jsonArray(items: [], totalCount: 0))
        #expect(throws: Error.self) { _ = try SettingsBackupManager.restore(from: deepData) }
        #expect(throws: Error.self) { _ = try SmartCollectionPredicate.decodeRuleSet(deepData) }

        let b64 = Data(deepObject.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        #expect(JWTDecoder.decode("eyJhbGciOiJIUzI1NiJ9.\(b64).sig") == nil)

        #if os(macOS)
        #expect(throws: Error.self) { _ = try SnippetPackReader.read(deepData) }
        #expect(PasteItemsDecoder.representations(in: deepData, limit: 100_000) == nil)
        #endif
    }

    // MARK: A2 — IDN punycode homograph hardening

    @Test(
        "A2: Cyrillic, Greek, and mixed-script IDN homographs stay ASCII punycode while clean Unicode scripts display"
    )
    func whenIDNLinkParsed_thenHomographsStayPunycode() {
        // Cyrillic "аррӏе.test" (both punycode and raw Unicode) must NEVER render as Unicode lookalike "apple".
        let cyrillic = LinkDisplay.parse("https://xn--80ak6aa92e.test/login")
        #expect(cyrillic?.host == "xn--80ak6aa92e.test")
        #expect(LinkDisplay.parse("https://аррӏе.test/login")?.host == "xn--80ak6aa92e.test")

        // Mixed Latin + Cyrillic spoof.
        let mixed = LinkDisplay.parse("https://xn--pypal-4ve.com/signin")
        #expect(mixed?.host == "xn--pypal-4ve.com")

        // Clean single-script Latin-1, Hebrew, and CJK labels remain readable.
        #expect(LinkDisplay.parse("https://münchen.de/karte")?.host == "münchen.de")
        #expect(LinkDisplay
            .safeDisplayHost(asciiHost: "xn--4dbrk0ce.co.il", unicodeHost: "ישראל.co.il") == "ישראל.co.il")
        #expect(LinkDisplay.safeDisplayHost(asciiHost: "xn--wgv71a.jp", unicodeHost: "日本.jp") == "日本.jp")

        // Cyrillic never resolves to Unicode even via safeDisplayHost directly.
        #expect(
            LinkDisplay.safeDisplayHost(asciiHost: "xn--80ak6aa92e.test", unicodeHost: "аррӏе.test")
                == "xn--80ak6aa92e.test"
        )
    }

    // MARK: A3 — Unicode bidi override stripping

    @Test("A3: bidi overrides are stripped from previews, filenames, tables, code, and popovers while keeping Hebrew")
    func whenBidiOverridesPresent_thenStrippedForDisplayOnly() {
        let spoofed = "invoice_\u{202E}gpj.exe"
        #expect(DisplayTextSanitizer.stripBidiOverrides(spoofed) == "invoice_gpj.exe")
        #expect(CardPreviewText.display(spoofed) == "invoice_gpj.exe")
        #expect(DetailPopoverContent.shown(spoofed).text == "invoice_gpj.exe")

        let fileSummary = FileClip.summary(of: "file:///tmp/report_\u{202E}fdp.command")
        #expect(!fileSummary.title.unicodeScalars.contains { DisplayTextSanitizer.isBidiControl($0) })

        // Genuine Hebrew text stays completely untouched.
        let hebrew = "שלום עולם"
        #expect(DisplayTextSanitizer.stripBidiOverrides(hebrew) == hebrew)
    }

    // MARK: A4 — Horizontal padding, blank-line padding, and CR heading spoofing

    @Test("A4: 400-space padding reveals command, hover collapses blank lines, CR comment never spoofs heading")
    func whenPaddingOrCROverwritePresent_thenPayloadStaysVisibleAndLiteral() {
        let padded = "ls -la /tmp" + String(repeating: " ", count: 400) + "; echo HIDDEN_OFF_CARD"
        let cardShown = CardPreviewText.display(padded)
        #expect(cardShown.contains("; echo HIDDEN_OFF_CARD"))
        #expect(cardShown.count < 50)

        let hoverPadded = "echo safe" + String(repeating: "\n", count: 12) + "echo HIDDEN_BELOW_FOLD"
        let hoverShown = DetailPopoverContent.shown(hoverPadded).text
        #expect(hoverShown == "echo safe\n\necho HIDDEN_BELOW_FOLD")

        // Bare \r followed by # never spoofs a Markdown heading.
        #expect(StructuredTextPreview.parse("echo harmless\r# hidden_cr_overwrite") == nil)
        // Even after ClipboardRules normalizes \r to \n, a # line glued under plain text does not spoof a heading.
        #expect(StructuredTextPreview.parse("echo harmless\n# hidden_cr_overwrite") == nil)
        // Legitimate Markdown headings still parse.
        #expect(StructuredTextPreview.parse("# Release Notes\n- Shipped") != nil)
        #expect(StructuredTextPreview.parse("Intro paragraph\n\n## Details") != nil)
    }

    // MARK: A12.2 — Snippet {{cursor}} spacing

    @Test("A12.2: skipping {{cursor}} trims awkward space before punctuation and avoids double spaces")
    func whenSnippetHasCursorBeforePunctuation_thenNoStraySpace() {
        #expect(SnippetCardText.plain("Hi {{cursor}}, thanks!") == "Hi, thanks!")
        #expect(SnippetCardText.plain("Hello {{cursor}} world") == "Hello world")
        #expect(SnippetCardText.plain("Note: {{cursor}}") == "Note: ")
    }

    // MARK: CardSpecimen precedence + N6 code-snippet + JSON formatBadge + new languages

    @Test("CardSpecimen precedence: Markdown and tables win over ingest entityHint, and code snippets stay standard")
    func whenMarkdownOrTableHasEntityHint_thenStructureWinsAndCodeSnippetStaysStandard() {
        let eventHint = EntityCardSpecimen.eventDate(
            monthShort: "DEC", dayNumber: "28", weekdayShort: "Mon", timeText: "10:00", title: "Meeting"
        )
        let markdown = CardSpecimen.decide(CardSpecimenInput(
            type: .text,
            text: "# Launch Checklist\n- [ ] Meet Dec 28 at 10:00",
            isConcealed: false,
            entityHint: eventHint
        ))
        if case .structuredText = markdown {} else {
            Issue.record("Expected Markdown to win over entityHint, got \(markdown)")
        }

        let tsv = CardSpecimen.decide(CardSpecimenInput(
            type: .text,
            text: "Item\tDate\nRelease\tDec 28",
            isConcealed: false,
            entityHint: eventHint
        ))
        if case .table = tsv {} else {
            Issue.record("Expected TSV table to win over entityHint, got \(tsv)")
        }

        // N6: a code-classified snippet must route to .standard so the card draws snippet pills, not raw {{input:...}}.
        let codeSnippet = CardSpecimen.decide(CardSpecimenInput(
            type: .code,
            text: "func greet() -> String { \"Hello {{input:Name}}\" }",
            isConcealed: false,
            isTemplate: true,
            detectedLanguage: "swift"
        ))
        #expect(codeSnippet == .standard)
    }

    @Test("JSON specimens expose {} / [] badges; XML, Dockerfile, GraphQL, and YAML classify cleanly without prose FPs")
    func whenCodeLanguagesClassified_thenStrictLensesMatchAndProseStaysText() {
        #expect(CodeCardSpecimen.parse(#"{"basil":60}"#, language: "json").formatBadge == "{}")
        #expect(CodeCardSpecimen.parse(#"[1,2,3]"#, language: "json").formatBadge == "[]")
        #expect(CodeCardSpecimen.parse("let x = 1", language: "swift").formatBadge == nil)

        #expect(ContentClassifier.classify(text: "<?xml version=\"1.0\"?>\n<root><a/></root>")
            .detectedLanguage == "xml")
        #expect(ContentClassifier.classify(text: "FROM swift:6.0\nWORKDIR /app\nRUN swift test")
            .detectedLanguage == "dockerfile")
        #expect(ContentClassifier.classify(text: "query GetRecipes($limit: Int) {\n  recipes(limit: $limit) { id }\n}")
            .detectedLanguage == "graphql")
        #expect(ContentClassifier.classify(text: "---\nname: pesto\nversion: 1.14.0\nplatform: macOS")
            .detectedLanguage == "yaml")
        #expect(ContentClassifier.classify(text: ":root {\n  --accent: #529D6E;\n  --surface: #F7F7F4;\n}")
            .detectedLanguage == "css")
        #expect(ContentClassifier.classify(text: "[package]\nname = \"pesto\"\nversion = \"1.14.0\"")
            .detectedLanguage == "toml")

        // Prose with colons, URLs, or bare env assignments must NOT trigger YAML/TOML/CSS.
        #expect(ContentClassifier.classify(text: "Note: pick up basil\nReminder: call mom\nLater: check mail")
            .type == .text)
        #expect(ContentClassifier
            .classify(text: "https://copypesto.net\nhttps://github.com/MichaelRo/copypesto\nhttps://apple.com")
            .type == .text)
        #expect(ContentClassifier.classify(text: "API_KEY = \"secret\"\nDB_HOST = \"localhost\"").type == .text)
    }

    // MARK: Security Obs #1, iOS Entity Actions, Cleaned Command, PDF icon, Collection name cap

    @Test("Security Obs #1: hidden secrets and concealed clips never offer Paste As or Copy As on Mac or iOS")
    func whenSecretOrConcealed_thenNoPasteAsOrCopyAs() {
        for platform in [CardMenuFacts.Platform.mac, .iOS] {
            var secret = CardMenuFacts(platform: platform, type: .text)
            secret.isHiddenSecret = true
            let secretAll = CardMenuModel.layout(for: secret).all
            #expect(!secretAll.contains(.pasteAs))
            #expect(!secretAll.contains(.copyAs))

            var concealed = CardMenuFacts(platform: platform, type: .text)
            concealed.isConcealed = true
            let concealedAll = CardMenuModel.layout(for: concealed).all
            #expect(!concealedAll.contains(.pasteAs))
            #expect(!concealedAll.contains(.copyAs))
        }
    }

    @Test("iOS long-press menu offers Open With for non-secret entity clips")
    func wheniOSClipHasEntityActions_thenOpenWithOfferedOnlyWhenReadable() {
        var phone = CardMenuFacts(platform: .iOS, type: .text)
        phone.hasEntityActions = true
        #expect(CardMenuModel.layout(for: phone).all.contains(.openWith))

        phone.isHiddenSecret = true
        #expect(!CardMenuModel.layout(for: phone).all.contains(.openWith))
    }

    @Test("ShellCommandCleaner strips prompts and joins line continuations only when needed")
    func whenShellCommandCopied_thenCleanedCommandStripsPromptsAndContinuations() {
        let cmd = "$ curl -s \\\n  https://copypesto.net/releases/"
        #expect(ShellCommandCleaner.cleaned(cmd) == "curl -s https://copypesto.net/releases/")
        #expect(ShellCommandCleaner.cleaned("❯ brew install --cask pesto") == "brew install --cask pesto")
        #expect(ShellCommandCleaner.cleaned("plain prose with no prompt") == nil)
    }

    @Test("PDF file icon uses doc.text.fill and collection user names cap at 80 chars")
    func whenPDFOrLongCollectionName_thenCleanSymbolAndLengthCap() {
        #expect(FileClip.symbolName(for: URL(fileURLWithPath: "/tmp/manual.pdf")) == "doc.text.fill")
        let longName = String(repeating: "A", count: 300)
        #expect(CollectionFilePolicy.sanitizedUserName(longName).count == 80)
    }

    private static func makeService(
        lastItemStore: any LastItemStoring = NoLastItemFile()
    ) throws
    -> (ModelContainer, StorageService) {
        let container = try ModelContainer(
            for: ClipboardItem.self, ClipboardBlob.self, DeletedItemTombstone.self, Pinboard.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let service = StorageService(
            modelContainer: container,
            environment: .testing { $0.lastItemStore = lastItemStore }
        )
        return (container, service)
    }

    // MARK: Brain #1 — Legacy color & masked secret preview sealing migration

    @Test("Brain #1: encryptLegacyPreviews seals legacy plaintext colors and legacySensitivityMaskedPreview rows")
    func whenLegacyColorAndMaskedSecretMigrated_thenBothSealedAndReadable() async throws {
        let (container, service) = try Self.makeService()
        let context = ModelContext(container)
        let legacyColor = ClipboardItem(
            type: .color, previewText: "#529D6E", contentHash: "c1", byteSize: 7, deviceID: "d", sequenceNumber: 1
        )
        let legacySecret = ClipboardItem(
            type: .text, previewText: "ghp_•••• (GitHub PAT)", sensitivity: .apiKey,
            sensitivityMaskedPreview: "ghp_•••• (GitHub PAT)", contentHash: "s1", byteSize: 40,
            deviceID: "d", sequenceNumber: 2
        )
        context.insert(legacyColor)
        context.insert(legacySecret)
        try context.save()

        let migrated = try await service.encryptLegacyPreviews()
        #expect(migrated == 2)

        let fresh = ModelContext(container)
        let items = try fresh.fetch(FetchDescriptor<ClipboardItem>())
        let colorAfter = try #require(items.first { $0.contentHash == "c1" })
        #expect(colorAfter.previewText.isEmpty)
        #expect(colorAfter.previewCiphertext != nil)
        #expect(colorAfter.displayPreviewText == "#529D6E")

        let secretAfter = try #require(items.first { $0.contentHash == "s1" })
        #expect(secretAfter.previewText.isEmpty)
        #expect(secretAfter.legacySensitivityMaskedPreview == nil)
        #expect(secretAfter.previewCiphertext != nil)
        #expect(secretAfter.sensitivityMaskedPreview == "ghp_•••• (GitHub PAT)")
        #expect(secretAfter.gridPreview == "ghp_•••• (GitHub PAT)")
    }

    @Test("ReDoS guard: adversarial dotted TOML header and repeated FROM Dockerfile lines stay linear time")
    func whenAdversarialTomlHeaderAndDockerfilePassed_thenClassifiesFastInLinearTime() {
        let clock = ContinuousClock()
        let badToml = "[a" + String(repeating: ".a", count: 250) + "!\nk = 1"
        let tomlElapsed = clock.measure {
            let result = ContentClassifier.classify(text: badToml)
            #expect(result.type == .text)
            #expect(result.detectedLanguage == nil)
        }
        #expect(tomlElapsed < .seconds(1))

        let badDockerfile = String(repeating: "FROM x\n", count: 7000)
        let dockerElapsed = clock.measure {
            let result = ContentClassifier.classify(text: badDockerfile)
            #expect(result.type == .text)
            #expect(result.detectedLanguage == nil)
        }
        #expect(dockerElapsed < .seconds(1))
    }

    @Test("FileVisualFamily maps all 10 file families, canonical labels, folders, and stacks cleanly")
    func whenClassifyingFileVisualKinds_thenAllTenFamiliesFoldersAndStacksMatch() {
        #expect(
            FileClip.visualKind(forText: "file:///tmp/recipe.pdf")
                == .single(family: .pdf, extensionLabel: "PDF", variant: .standard)
        )
        #expect(
            FileClip.visualKind(forText: "file:///tmp/tokens.json")
                == .single(family: .code, extensionLabel: "JSON", variant: .braces)
        )
        #expect(
            FileClip.visualKind(forText: "file:///tmp/App.swift")
                == .single(family: .code, extensionLabel: "SWIFT", variant: .standard)
        )
        #expect(
            FileClip.visualKind(forText: "file:///tmp/README.markdown")
                == .single(family: .document, extensionLabel: "MD", variant: .standard)
        )
        #expect(
            FileClip.visualKind(forText: "file:///tmp/budget.numbers")
                == .single(family: .spreadsheet, extensionLabel: "NUM", variant: .standard)
        )
        #expect(
            FileClip.visualKind(forText: "file:///tmp/pitch.keynote")
                == .single(family: .presentation, extensionLabel: "KEY", variant: .standard)
        )
        #expect(
            FileClip.visualKind(forText: "file:///tmp/shot.png")
                == .single(family: .imageDesign, extensionLabel: "PNG", variant: .standard)
        )
        #expect(
            FileClip.visualKind(forText: "file:///tmp/logo.fig")
                == .single(family: .imageDesign, extensionLabel: "FIG", variant: .vector)
        )
        #expect(
            FileClip.visualKind(forText: "file:///tmp/demo.mov")
                == .single(family: .video, extensionLabel: "MOV", variant: .standard)
        )
        #expect(
            FileClip.visualKind(forText: "file:///tmp/theme.flac")
                == .single(family: .audio, extensionLabel: "FLAC", variant: .standard)
        )
        #expect(
            FileClip.visualKind(forText: "file:///tmp/Pesto.dmg")
                == .single(family: .archive, extensionLabel: "DMG", variant: .standard)
        )
        #expect(
            FileClip.visualKind(forText: "file:///tmp/Makefile")
                == .single(family: .generic, extensionLabel: nil, variant: .standard)
        )
        #expect(FileClip.visualKind(forText: "file:///tmp/Projects/") == .folder)
        #expect(FileClip
            .visualKind(forText: "file:///tmp/a.pdf\nfile:///tmp/b.png\nfile:///tmp/c.zip") == .stack(count: 3))
    }

    @Test("FileVisualFamily blocks Unicode case-folding extension spoofs and bounds huge file lists")
    func whenAdversarialExtensionsOrHugeFileListsPassed_thenSpoofsStayGenericAndScanCaps() {
        #expect(
            FileClip.visualKind(forExtension: "markdown")
                == .single(family: .document, extensionLabel: "MD", variant: .standard)
        )
        #expect(
            FileClip.visualKind(forExtension: "GQL")
                == .single(family: .code, extensionLabel: "GQL", variant: .standard)
        )
        for spoof in ["cß", "jſ", "ıni", "pKg", "пдф"] {
            #expect(FileClip.canonicalExtensionLabel(for: spoof) == nil, "spoof \(spoof) must not produce a ribbon")
            #expect(FileClip.visualFamily(forExtension: spoof) == .generic, "spoof \(spoof) must stay generic")
        }
        let huge = String(repeating: "file:///tmp/a.pdf\n", count: 50_000)
        #expect(FileClip.visualKind(forText: huge) == .stack(count: 100))
    }

    @Test("WidgetSnapshotSelection preserves canonical short extensions (>5 chars) and multi-file stack titles")
    func whenBuildingWidgetSnapshotForFiles_thenCanonicalExtensionsAndStackTitlesPreserved() throws {
        let container = try ModelContainer(
            for: ClipboardItem.self, ClipboardBlob.self, DeletedItemTombstone.self, Pinboard.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        let md = ClipboardItem(
            type: .file, previewText: "file:///tmp/README.markdown",
            contentHash: "wmd", byteSize: 27, deviceID: "d", sequenceNumber: 1
        )
        let multi = ClipboardItem(
            type: .file,
            previewText: "file:///tmp/a.pdf\nfile:///tmp/b.pdf\nfile:///tmp/c.pdf\nfile:///tmp/d.pdf\nfile:///tmp/e.pdf",
            contentHash: "wmulti", byteSize: 90, deviceID: "d", sequenceNumber: 2
        )
        let spoof = ClipboardItem(
            type: .file, previewText: "file:///tmp/evil.cß",
            contentHash: "wspoof", byteSize: 19, deviceID: "d", sequenceNumber: 3
        )
        context.insert(md)
        context.insert(multi)
        context.insert(spoof)
        try context.save()

        let clips = WidgetSnapshotSelection.clips(from: [spoof, multi, md], reader: .init(source: { _ in nil }))
        let mdClip = try #require(clips.first { $0.id == md.id })
        #expect(mdClip.fileExtension == "MD")
        #expect(mdClip.text == "README.markdown")

        let multiClip = try #require(clips.first { $0.id == multi.id })
        #expect(multiClip.fileSymbol == "doc.on.doc.fill")
        #expect(multiClip.fileExtension == nil)
        #expect(multiClip.text == "5 files")

        let spoofClip = try #require(clips.first { $0.id == spoof.id })
        #expect(spoofClip.fileExtension == nil)
    }

    // MARK: Security Obs #3 — last-item.json suppressed while content covered

    @Test("Security Obs #3: StorageService clears and suppresses last-item.json while content cover is active")
    func whenContentCovered_thenLastItemClearedAndSuppressed() async throws {
        let store = RecordingLastItemStore()
        let (_, service) = try Self.makeService(lastItemStore: store)
        _ = try await service.ingest(PasteboardCapture.text("hello visible"))
        #expect(store.lastPreview() == "hello visible")

        await service.setContentCovered(true)
        #expect(store.lastPreview() == nil)

        _ = try await service.ingest(PasteboardCapture.text("copied while covered"))
        #expect(store.lastPreview() == nil)

        await service.setContentCovered(false)
        _ = try await service.ingest(PasteboardCapture.text("visible again"))
        #expect(store.lastPreview() == "visible again")
    }

    // MARK: A10 — Oversized pasteboard capture drops bytes before retaining

    #if os(macOS)
    @Test(
        "A10: oversized pasteboard capture carries oversizedByteCount with empty payload and StorageService rejects it"
    )
    func whenOversizedPasteboardCapture_thenPayloadEmptyAndIngestThrowsTooLarge() async throws {
        let oversizeBytes = ClipSizePolicy.maxTextBytes + 1_000_000
        let capture = PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text",
            payload: Data(),
            payloadString: nil,
            contentHash: "",
            oversizedByteCount: oversizeBytes
        )
        let (_, service) = try Self.makeService()
        await #expect(throws: ClipSizePolicy.TooLarge.self) {
            _ = try await service.ingest(capture)
        }
    }
    #endif
}

private final class RecordingLastItemStore: LastItemStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var current: (id: UUID, preview: String)?

    func write(id: UUID, preview: String, type _: String, timestamp _: Date, sourceApp _: String?) {
        lock.withLock { current = (id, preview) }
    }

    func clear() {
        lock.withLock { current = nil }
    }

    func clear(ifItemID id: UUID) {
        lock.withLock { if current?.id == id { current = nil } }
    }

    func lastPreview() -> String? {
        lock.withLock { current?.preview }
    }
}
