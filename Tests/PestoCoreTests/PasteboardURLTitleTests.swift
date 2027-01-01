// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Zero-network local pasteboard URL-title capture (GHE-2)")
struct PasteboardURLTitleTests {
    @Test("extracts sanitized title from public.url-name for custom GHE PR link")
    func whenPublicURLNamePresent_thenExtractsSanitizedTitle() {
        let url = "https://github.corp.example.com/platform/payments/pull/482"
        let title = PasteboardURLTitle.extract(
            urlString: url,
            urlName: "Fix Zscaler retry backoff \u{202E} · Pull Request #482",
            webURLsWithTitle: nil,
            htmlData: nil
        )
        #expect(title == "Fix Zscaler retry backoff · Pull Request #482")
    }

    @Test("extracts title from WebURLsWithTitlePboardType matching URL")
    func whenWebURLsWithTitlePresent_thenExtractsMatchingTitle() throws {
        let url = "https://ghe.example.org/org/repo/pull/99"
        let plist: [[String]] = [[url], ["Add zero-copy framing (#99)"]]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        let title = PasteboardURLTitle.extract(
            urlString: url,
            urlName: nil,
            webURLsWithTitle: data,
            htmlData: nil
        )
        #expect(title == "Add zero-copy framing (#99)")
    }

    @Test("extracts title from matching HTML anchor and rejects mismatched href or raw URL text")
    func whenHTMLAnchorMatchesURL_thenExtractsAnchorTextOnlyOnMatch() {
        let url = "https://code.example.com/team/svc/pull/123"
        let matchingHTML = Data(#"<a href="https://code.example.com/team/svc/pull/123">Migrate auth tokens</a>"#.utf8)
        let mismatchedHTML = Data(#"<a href="https://evil.example.com/other">Wrong target</a>"#.utf8)
        let rawURLHTML = Data(
            #"<a href="https://code.example.com/team/svc/pull/123">https://code.example.com/team/svc/pull/123</a>"#
                .utf8
        )
        let loginHTML = Data(#"<a href="https://code.example.com/team/svc/pull/123">Sign in to GitHub</a>"#.utf8)

        #expect(PasteboardURLTitle
            .extract(urlString: url, urlName: nil, webURLsWithTitle: nil, htmlData: matchingHTML) ==
            "Migrate auth tokens")
        #expect(PasteboardURLTitle.extract(
            urlString: url,
            urlName: nil,
            webURLsWithTitle: nil,
            htmlData: mismatchedHTML
        ) == nil)
        #expect(PasteboardURLTitle
            .extract(urlString: url, urlName: nil, webURLsWithTitle: nil, htmlData: rawURLHTML) == nil)
        #expect(PasteboardURLTitle
            .extract(urlString: url, urlName: nil, webURLsWithTitle: nil, htmlData: loginHTML) == nil)

        // Security audit regressions: Unicode case-folding length changes (Turkish İ), data-href spoofing,
        // <style>/<script> stripping, and single-pass entity decoding (&amp;lt; stays &lt;).
        let turkish = Data(
            (
                String(repeating: "\u{0130}", count: 10)
                    + #"<a href="https://code.example.com/team/svc/pull/123">"#
                    + #"Safe &amp;lt;Title&amp;gt;<style>.x{}</style></a>"#
            ).utf8
        )
        #expect(
            PasteboardURLTitle.extract(urlString: url, urlName: nil, webURLsWithTitle: nil, htmlData: turkish)
                == "Safe &lt;Title&gt;"
        )
        let dataHrefSpoof = Data(
            #"<a data-href="https://code.example.com/team/svc/pull/123" href="https://evil.example.com">Spoofed</a>"#
                .utf8
        )
        #expect(
            PasteboardURLTitle.extract(urlString: url, urlName: nil, webURLsWithTitle: nil, htmlData: dataHrefSpoof)
                == nil
        )
    }

    @Test("HTML anchor parser resists quoted-attribute spoofing, preserves spacing, skips empty icons, and stays O(n)")
    func whenAdversarialOrPrettyHTMLAnchor_thenExtractsSafelyInLinearTime() {
        let url = "https://code.example.com/team/svc/pull/123"
        let quotedSpoof = Data(
            #"<a title="see href='https://code.example.com/team/svc/pull/123'" href="https://evil.example.com">Spoofed</a>"#
                .utf8
        )
        #expect(
            PasteboardURLTitle.extract(urlString: url, urlName: nil, webURLsWithTitle: nil, htmlData: quotedSpoof)
                == nil
        )
        let prettyHTML = Data("<a href=\"\(url)\">Fix Zscaler\n\tretry backoff</a>".utf8)
        #expect(
            PasteboardURLTitle.extract(urlString: url, urlName: nil, webURLsWithTitle: nil, htmlData: prettyHTML)
                == "Fix Zscaler retry backoff"
        )
        let iconThenTitle = Data("<a href=\"\(url)\"><svg></svg></a><a href=\"\(url)\">Fix retry queue</a>".utf8)
        #expect(
            PasteboardURLTitle.extract(urlString: url, urlName: nil, webURLsWithTitle: nil, htmlData: iconThenTitle)
                == "Fix retry queue"
        )
        let manyLT = Data(("<a href=\"\(url)\">" + String(repeating: "<", count: 50_000) + "</a>").utf8)
        let start = ContinuousClock.now
        _ = PasteboardURLTitle.extract(urlString: url, urlName: nil, webURLsWithTitle: nil, htmlData: manyLT)
        #expect(ContinuousClock.now - start < .milliseconds(500))
    }

    @Test("does not perform extra pasteboard reads on concealed copies or multi-line text starting with https://")
    func whenConcealedOrMultiLine_thenSkipsExtraURLTitleReads() {
        let board = FakePasteboard()
        let urlNameType = NSPasteboard.PasteboardType("public.url-name")
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        board.write(
            types: [.URL, urlNameType, concealed],
            data: [.URL: Data("https://github.corp.example.com/a/b/pull/1".utf8), urlNameType: Data("Secret".utf8)]
        )
        let concealedTitle = PasteboardURLTitle.extract(
            for: .URL,
            string: "https://github.corp.example.com/a/b/pull/1",
            richHTML: nil,
            types: [.URL, urlNameType, concealed],
            on: board
        )
        #expect(concealedTitle == nil)
        #expect(board.contentReads == 0)

        let multiLineTitle = PasteboardURLTitle.extract(
            for: .string,
            string: "https://github.corp.example.com/a/b/pull/1\nsecond line",
            richHTML: nil,
            types: [.string, urlNameType],
            on: board
        )
        #expect(multiLineTitle == nil)
        #expect(board.contentReads == 0)
    }

    @Test(
        "rejects URLs with embedded credentials, URL/authority titles, and falls back when public.url-name is trivial"
    )
    func whenURLHasCredentialsOrTrivialName_thenRejectsLeakAndFallsBackToHTML() {
        let credURL = "https://alice:hunter2@github.corp.example.com/org/repo/pull/42?tab=files"
        #expect(
            PasteboardURLTitle.extract(
                urlString: credURL,
                urlName: "alice:hunter2@github.corp.example.com",
                webURLsWithTitle: nil,
                htmlData: Data("<a href=\"\(credURL)\">Real PR Title</a>".utf8)
            ) == nil
        )
        let resetURL = "https://app.example.com/reset?token=abc123&next=/"
        #expect(
            PasteboardURLTitle.extract(
                urlString: resetURL,
                urlName: "https://app.example.com/reset?token=abc123",
                webURLsWithTitle: nil,
                htmlData: nil
            ) == nil
        )

        // When `public.url-name` is a trivial echo, pasteboard extraction must fall back to HTML anchor title.
        let board = FakePasteboard()
        let urlNameType = NSPasteboard.PasteboardType("public.url-name")
        let prURL = "https://github.corp.example.com/org/repo/pull/42"
        let html = Data("<a href=\"\(prURL)\">Fix auth race</a>".utf8)
        board.write(
            types: [.URL, urlNameType, .html],
            data: [.URL: Data(prURL.utf8), urlNameType: Data(prURL.utf8), .html: html]
        )
        #expect(
            PasteboardURLTitle.extract(
                for: .URL, string: prURL, richHTML: html, types: [.URL, urlNameType, .html], on: board
            ) == "Fix auth race"
        )

        // LinkShape+Repository rejects pull/0 and loose non-numeric/non-hex forge paths.
        #expect(
            LinkShape.parse(host: "git.corp.internal", path: "/org/repo/pull/0")
                == .breadcrumb(host: "git.corp.internal", segments: ["org", "repo", "pull"])
        )
        #expect(
            LinkShape.parse(host: "acme.ghe.com", path: "/org/repo/pull/new")
                == .repository(host: "acme.ghe.com", owner: "org", repo: "repo", detail: "pull/new")
        )
        #expect(
            LinkShape.parse(host: "acme.ghe.com", path: "/org/repo/commit/nothex")
                == .repository(host: "acme.ghe.com", owner: "org", repo: "repo", detail: "commit/nothex")
        )
    }

    @Test("PasteboardWatcher captures local URL title from public.url-name without extra reads on plain text")
    func whenWatcherSeesURLWithURLName_thenCapturesPasteboardTitle() async {
        let board = FakePasteboard()
        let watcher = PasteboardWatcher(
            pasteboard: board,
            frontmostProvider: FakeFrontmost(bundleID: "com.apple.Safari")
        )
        let collector = CaptureCollector()
        await watcher.onCapture { collector.append($0) }

        let url = "https://github.corp.example.com/org/repo/pull/77"
        let urlNameType = NSPasteboard.PasteboardType("public.url-name")
        board.write(
            types: [.URL, .string, urlNameType],
            data: [
                .URL: Data(url.utf8),
                .string: Data(url.utf8),
                urlNameType: Data("Ship rate-limit guard (#77)".utf8)
            ],
            strings: [
                .URL: url,
                .string: url,
                urlNameType: "Ship rate-limit guard (#77)"
            ]
        )
        await watcher.tick()

        #expect(collector.first?.pasteboardTitle == "Ship rate-limit guard (#77)")
    }

    @Test("StorageService seals local pasteboard URL title into ogTitle and blocks sensitive titles")
    func whenIngestingURLWithPasteboardTitle_thenSealsTitleAndRespectsSensitivity() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())

        let url = "https://github.corp.example.com/org/repo/pull/55"
        let capture = PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text",
            payload: Data(url.utf8),
            payloadString: url,
            frontmostBundleID: "com.apple.Safari",
            contentHash: Data(url.utf8).sha256Hex,
            pasteboardTitle: "Refactor retry queue (#55)"
        )
        try await service.ingest(capture)

        let context = ModelContext(container)
        let items = try context.fetch(FetchDescriptor<ClipboardItem>())
        let saved = try #require(items.first)
        #expect(saved.type == .url)
        #expect(saved.ogTitle == "Refactor retry queue (#55)")
        #expect(saved.linkPreviewFetched == false, "local title must not block future OG image fetch on public URLs")

        let secretURL = "https://github.corp.example.com/org/repo/pull/56"
        let secretCapture = PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text",
            payload: Data(secretURL.utf8),
            payloadString: secretURL,
            frontmostBundleID: "com.apple.Safari",
            contentHash: Data(secretURL.utf8).sha256Hex,
            pasteboardTitle: "ghp_1234567890abcdef1234567890abcdef1234"
        )
        try await service.ingest(secretCapture)
        let allItems = try context.fetch(FetchDescriptor<ClipboardItem>())
        let secretSaved = try #require(allItems.first { $0.displayPreviewText == secretURL })
        #expect(secretSaved.ogTitle == nil, "sensitive local title must never be stored in ogTitle")
    }
}
#endif
