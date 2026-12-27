// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite(
    "CardSpecimen Pass 2: IPv4/UUID/SHA, Swiss Vault secrets, tabular cells, meeting/Jira/media links, and curl lens"
)
struct CardSpecimenPass2Tests {
    // MARK: - IPv4 vs Phone Regression & Technical Tokens

    @Test("10-digit and 11-digit IPv4 addresses are never misclassified as phone numbers")
    func whenIPv4HasTenOrElevenDigits_thenNotAPhone() {
        let ipv4Samples = [
            "192.168.1.100",
            "192.168.10.25",
            "172.16.254.10",
            "192.168.100.10",
            "10.0.0.1"
        ]
        for ip in ipv4Samples {
            #expect(EntityCardSpecimen.parseInstant(ip) == nil, "\(ip) must not parse as an entity/phone")
            #expect(
                CardSpecimen.decide(CardSpecimenInput(type: .text, text: ip, isConcealed: false))
                    == .shortText(.ipAddress(address: ip, suffix: nil)),
                "\(ip) should render as an IPv4 token"
            )
        }
        // Genuine dot-formatted US phone numbers still parse as phone entities.
        #expect(EntityCardSpecimen.parseInstant("555.123.4567") == .phone(prefix: nil, body: "555.123.4567"))
        #expect(EntityCardSpecimen.parseInstant("1.800.555.0199") == .phone(prefix: nil, body: "1.800.555.0199"))
    }

    @Test("IPv4 CIDR/port, 36-char UUIDs, and hex Git SHAs render as monospaced tokens while OTPs stay calm")
    func whenNetworkUUIDOrSHA_thenShortTextMonospacedAndOTPsBlocked() {
        #expect(
            ShortTextSpecimen.parse("10.0.0.0/24") == .ipAddress(address: "10.0.0.0", suffix: "/24")
        )
        #expect(
            ShortTextSpecimen.parse("192.168.1.1:8080") == .ipAddress(address: "192.168.1.1", suffix: ":8080")
        )
        #expect(ShortTextSpecimen.parse("999.168.1.1") != .ipAddress(address: "999.168.1.1", suffix: nil))

        let uuid = "550e8400-e29b-41d4-a716-446655440000"
        #expect(
            ShortTextSpecimen.parse(uuid)
                == .uuid(prefix: "550e8400", rest: "-e29b-41d4-a716-446655440000")
        )

        if case let .headline(text, _, _, mono) = ShortTextSpecimen.parse("a1b2c3d") {
            #expect(text == "a1b2c3d" && mono)
        } else {
            Issue.record("Expected monospaced short Git SHA")
        }

        let fullSHA = "98a0c668f6bc4ad3edaddace0123456789abcdef"
        if case let .headline(text, _, _, mono) = ShortTextSpecimen.parse(fullSHA) {
            #expect(text == fullSHA && mono)
        } else {
            Issue.record("Expected monospaced full 40-char Git SHA")
        }

        // Pure numeric 6–8 digit codes must remain blocked by OTP guard.
        #expect(ShortTextSpecimen.parse("482910") == nil)
        #expect(ShortTextSpecimen.parse("12345678") == nil)
    }

    // MARK: - Swiss Vault Secret Mask Formatter

    @Test("SecretMaskFormatter parses all 9 secret categories cleanly with zero password length disclosure")
    func whenSecretsFormatted_thenSwissVaultMasksPreservePrivacyInvariants() {
        let card = SecretMaskFormatter.parse(category: .creditCard, maskedPreview: "•••• •••• •••• 4242")
        #expect(card.symbolName == "creditcard")
        #expect(card.eyebrowLabel == "Card")
        #expect(card.tailAccent == "4242")
        #expect(card.compactMask == "•••• 4242")
        #expect(card.subline == nil)

        let gh = SecretMaskFormatter.parse(
            category: .oauthToken,
            maskedPreview: "ghp_•••• (GitHub PAT, 36 characters hidden)"
        )
        #expect(gh.eyebrowLabel == "GitHub PAT")
        #expect(gh.leadAccent == "ghp_")
        #expect(gh.maskBody == "••••••••••••")
        #expect(gh.subline == "36 characters hidden")

        let jwt = SecretMaskFormatter.parse(category: .jwt, maskedPreview: "•••• (248 characters hidden)")
        #expect(jwt.eyebrowLabel == "JWT")
        #expect(jwt.leadAccent == "eyJ")
        #expect(jwt.maskBody == "•••.••••••.••••")
        #expect(jwt.subline == "248 characters hidden")

        let pem = SecretMaskFormatter.parse(category: .privateKey, maskedPreview: "•••• (1,675 characters hidden)")
        #expect(pem.isPEMBlock)
        #expect(pem.subline == "1675 characters hidden" || pem.subline == "1,675 characters hidden")

        let pemThousand = SecretMaskFormatter.parse(
            category: .privateKey,
            maskedPreview: "•••• (1,000 characters hidden)"
        )
        #expect(pemThousand.subline == "1000 characters hidden" || pemThousand.subline == "1,000 characters hidden")

        // Credit card ignores any parenthetical numbers when extracting last4.
        let cardParen = SecretMaskFormatter.parse(
            category: .creditCard,
            maskedPreview: "•••• •••• •••• 4242 (16 digits)"
        )
        #expect(cardParen.tailAccent == "4242")

        let pw = SecretMaskFormatter.parse(category: .password, maskedPreview: "••••")
        #expect(pw.leadAccent == nil && pw.tailAccent == nil && pw.subline == nil)
        #expect(pw.maskBody == "••••••••••••")

        let marked = SecretMaskFormatter.parse(category: .markedSecret, maskedPreview: "••••")
        #expect(marked.leadAccent == nil && marked.tailAccent == nil && marked.subline == nil)

        let ssn = SecretMaskFormatter.parse(category: .ssn, maskedPreview: "•••-••-••••")
        #expect(ssn.maskBody == "••• – •• – ••••")
        #expect(ssn.subline == nil)

        let cred = SecretMaskFormatter.parse(category: .credential, maskedPreview: "Hidden credential")
        #expect(cred.subline == "Temporary")
    }

    // MARK: - Spreadsheet / Tabular Cells

    @Test("TSV, Markdown pipe tables, and clean CSV parse into tabular specimens while prose with commas does not")
    func whenTabularText_thenParsesTableAndRejectsProse() {
        let tsv = "Item\tQty\tPrice\nBasil\t2\t$4.50\nPine nuts\t1\t$12.00\nOlive oil\t1\t$18.50"
        guard let table = TabularSpecimen.parse(tsv) else {
            Issue.record("Expected TSV table")
            return
        }
        #expect(table.headers == ["Item", "Qty", "Price"])
        #expect(table.rows.count == 3)
        #expect(table.numericColumns == [false, true, true])
        #expect(table.totalRows == 4 && table.totalColumns == 3 && !table.isTruncated)

        // Large real spreadsheet (> 500 chars) cut mid-row on the last line still parses and flags truncation.
        let longRows = (1...20).map { "Row item \($0) with descriptive text\t\($0)\t$\($0).99" }
        let longTSV = "Item\tQty\tPrice\n" + longRows.joined(separator: "\n")
        #expect(longTSV.count > CardPreviewText.previewLength)
        guard let longTable = TabularSpecimen.parse(longTSV) else {
            Issue.record("Expected >500-char truncated TSV to still parse cleanly")
            return
        }
        #expect(longTable.headers == ["Item", "Qty", "Price"])
        #expect(longTable.isTruncated)

        let mdPipe = "| Metric | Budget |\n| --- | --- |\n| Scroll | 60 fps |\n| Search | < 4 ms |"
        guard let pipeTable = TabularSpecimen.parse(mdPipe) else {
            Issue.record("Expected Markdown pipe table")
            return
        }
        #expect(pipeTable.headers == ["Metric", "Budget"])
        #expect(pipeTable.rows.count == 2)

        let csv = "\"Pine nuts, raw\",2,$12.50\nBasil,4,$4.00\nParmesan,1,$9.50"
        #expect(TabularSpecimen.parse(csv) != nil)

        // Prose with commas must never trigger a table.
        let prose = "First, pick up the basil from the market.\n"
            + "Second, toast the pine nuts gently.\n"
            + "Third, grate the cheese."
        #expect(TabularSpecimen.parse(prose) == nil)

        // Gate 0: concealed clips never parse as tables.
        #expect(
            CardSpecimen.decide(CardSpecimenInput(type: .text, text: tsv, isConcealed: true)) == .standard
        )
    }

    // MARK: - Meeting, Jira, and Media Smart Links

    @Test("Zoom, Meet, Teams, Jira, and YouTube/Spotify parse safely with zero passcodes or spoofing")
    func whenMeetingJiraOrMediaLink_thenParsesSafely() {
        let zoom = LinkShape.parse(host: "us02web.zoom.us", path: "/j/84219304412?pwd=TOPSECRET")
        #expect(zoom == .meeting(provider: "Zoom", host: "us02web.zoom.us", roomCode: "842 1930 4412"))

        let meet = LinkShape.parse(host: "meet.google.com", path: "/abc-defg-hij?authuser=1")
        #expect(meet == .meeting(provider: "Google Meet", host: "meet.google.com", roomCode: "abc-defg-hij"))

        // Non-room Google Meet paths must not match as room codes.
        let meetLanding = LinkShape.parse(host: "meet.google.com", path: "/landing-page")
        if case .meeting = meetLanding {
            Issue.record("meet.google.com/landing-page must not match .meeting")
        }

        let teams = LinkShape.parse(host: "teams.microsoft.com", path: "/l/meetup-join/19%3ameeting_OPAQUE_TOKEN/0")
        #expect(teams == .meeting(provider: "Teams", host: "teams.microsoft.com", roomCode: "Meeting"))

        let spoofed = LinkShape.parse(host: "zoom.us@evil.com", path: "/j/84219304412")
        if case .meeting = spoofed {
            Issue.record("Spoofed userinfo host must never match .meeting")
        }

        // Trailing '@' must collapse to empty host, never preserving userinfo as host.
        let trailingAt = LinkShape.parse(host: "evil.com@", path: "/path")
        #expect(trailingAt == .breadcrumb(host: "", segments: ["path"]))

        // Bare leading-dot subdomain must never match Jira.
        let bareDotJira = LinkShape.parse(host: ".atlassian.net", path: "/browse/PES-214")
        if case .workspaceDoc = bareDotJira {
            Issue.record("Bare .atlassian.net must not match Jira")
        }

        let jira = LinkShape.parse(host: "acme.atlassian.net", path: "/browse/PES-214")
        #expect(jira == .workspaceDoc(provider: "Jira", title: "PES-214", breadcrumb: "acme.atlassian.net"))

        let yt = LinkShape.parse(host: "www.youtube.com", path: "/watch?v=dQw4w9WgXcQ&si=TRACKING")
        #expect(yt == .mediaLink(provider: "YouTube", host: "youtube.com", detail: "Video", itemHint: "dQw4w9WgXcQ"))

        let spotify = LinkShape.parse(host: "open.spotify.com", path: "/track/4cOdK2wGLETKBW3PvgPWqT?si=TRACKING")
        #expect(
            spotify
                == .mediaLink(
                    provider: "Spotify",
                    host: "open.spotify.com",
                    detail: "Track",
                    itemHint: "track/4cOdK2wGLET\u{2026}"
                )
        )
    }

    // MARK: - HTTP / curl Request Lens

    @Test("multi-line curl commands parse into safe HTTP request lenses without leaking headers, queries, or bodies")
    func whenCurlCommand_thenSafeHTTPRequestLens() {
        let curl = """
        curl -X POST 'https://api.copypesto.net/v1/clips?token=SUPERSECRET' \\
          -x http://proxyuser:proxypass@proxy.corp:8080 \\
          --oauth2-bearer SECRET_BEARER \\
          -H "Content-Type: application/json" \\
          -H "X-Custom: SECRET_HDR" \\
          -u admin:PASS123 \\
          -d '{"secret":"value"}'
        """
        let specimen = CodeCardSpecimen.parse(curl, language: "bash")
        guard case let .httpRequest(method, host, path, summary) = specimen else {
            Issue.record("Expected .httpRequest, got \(specimen)")
            return
        }
        #expect(method == "POST")
        #expect(host == "api.copypesto.net")
        #expect(path == "/v1/clips")
        #expect(summary == "JSON body · 2 headers")
        let combined = "\(method) \(host) \(path ?? "") \(summary ?? "")"
        #expect(!combined.contains("SUPERSECRET"))
        #expect(!combined.contains("SECRET_HDR"))
        #expect(!combined.contains("SECRET_BEARER"))
        #expect(!combined.contains("proxy.corp"))
        #expect(!combined.contains("proxypass"))
        #expect(!combined.contains("PASS123"))
        #expect(!combined.contains("value"))

        // Proxy flag placed BEFORE the target URL must still select the target URL, not the proxy URL.
        let proxyFirst = "curl -x http://proxy.corp:8080 --url https://api.copypesto.net/v1/health -H 'Accept: */*'"
        guard case let .httpRequest(m2, h2, p2, s2) = CodeCardSpecimen.parse(proxyFirst, language: "bash") else {
            Issue.record("Expected .httpRequest for proxy-first curl")
            return
        }
        #expect(m2 == "GET" && h2 == "api.copypesto.net" && p2 == "/v1/health" && s2 == "1 header")

        // Bidi override characters in URL path are stripped.
        let bidiCurl = "curl https://api.copypesto.net/v1/\u{202E}live"
        if case let .httpRequest(_, _, bidiPath, _) = CodeCardSpecimen.parse(bidiCurl, language: "bash") {
            #expect(bidiPath == "/v1/live")
        } else {
            Issue.record("Expected sanitized bidi curl path")
        }
    }

    @Test("Apple Music, X, Instagram, TikTok, LinkedIn, Telegram, WhatsApp, and Facebook links extract clean anatomy")
    func whenSocialAndMusicLinksParsed_thenCleanAnatomyAndQueryStrippingHold() {
        for sample in Self.socialLinkSamples {
            guard case let .mediaLink(provider, _, detail, hint) = LinkShape.parse(
                host: sample.host, path: sample.path
            ) else {
                Issue.record("Expected .mediaLink for \(sample.host)\(sample.path)")
                continue
            }
            #expect(provider == sample.provider)
            #expect(detail == sample.detail)
            #expect(hint == sample.hint)
        }
    }

    private struct SocialLinkSample {
        let host: String
        let path: String
        let provider: String
        let detail: String?
        let hint: String?
    }

    private static let socialLinkSamples: [SocialLinkSample] = [
        .init(
            host: "music.apple.com",
            path: "/us/album/in-rainbows/1109714933",
            provider: "Apple Music",
            detail: "Album",
            hint: "in rainbows"
        ),
        .init(
            host: "x.com",
            path: "/copypesto/status/123456789?s=20",
            provider: "X",
            detail: "Post",
            hint: "@copypesto"
        ),
        .init(
            host: "www.instagram.com",
            path: "/reel/Cx12345/?igsh=secret",
            provider: "Instagram",
            detail: "Reel",
            hint: nil
        ),
        .init(
            host: "www.tiktok.com",
            path: "/@basilchef/video/7123456",
            provider: "TikTok",
            detail: "Video",
            hint: "@basilchef"
        ),
        .init(
            host: "www.linkedin.com",
            path: "/in/jane-doe",
            provider: "LinkedIn",
            detail: "Profile",
            hint: "jane doe"
        ),
        .init(host: "t.me", path: "/copypesto/42", provider: "Telegram", detail: "Message", hint: "@copypesto"),
        .init(host: "t.me", path: "/s/copypesto/42", provider: "Telegram", detail: "Message", hint: "@copypesto"),
        .init(host: "t.me", path: "/c/1234567890/42", provider: "Telegram", detail: "Message", hint: nil),
        .init(host: "t.me", path: "/addstickers/MyPack", provider: "Telegram", detail: nil, hint: nil),
        .init(
            host: "wa.me",
            path: "/15551234567?text=private%20draft",
            provider: "WhatsApp",
            detail: "Chat",
            hint: "+15551234567"
        ),
        .init(host: "chat.whatsapp.com", path: "/AbCdEfGhIjK", provider: "WhatsApp", detail: "Group", hint: nil),
        .init(
            host: "www.facebook.com",
            path: "/groups/pesto-lovers",
            provider: "Facebook",
            detail: "Group",
            hint: "pesto lovers"
        )
    ]

    @Test("HistoryIndex indexes non-secret synthesized card-face labels (symbol name, carrier, link provider)")
    func whenSearchingSynthesizedCardLabels_thenNonSecretClipsMatchAndSecretsStayExcluded() {
        let emDash = ClipboardItem(
            type: .text, sourceAppName: "Notes", previewText: "\u{2014}",
            contentHash: "h1", byteSize: 3, deviceID: "d", sequenceNumber: 1
        )
        let ups = ClipboardItem(
            type: .text, sourceAppName: "Mail", previewText: "1Z999AA10123456784",
            contentHash: "h2", byteSize: 18, deviceID: "d", sequenceNumber: 2
        )
        let yt = ClipboardItem(
            type: .url, sourceAppName: "Safari", previewText: "https://youtu.be/dQw4w9WgXcQ?si=track",
            contentHash: "h3", byteSize: 38, deviceID: "d", sequenceNumber: 3
        )
        let wa = ClipboardItem(
            type: .url, sourceAppName: "Safari", previewText: "https://wa.me/15551234567?text=hidden",
            contentHash: "h4", byteSize: 38, deviceID: "d", sequenceNumber: 4
        )
        let secret = ClipboardItem(
            type: .text, sourceAppName: "Terminal", previewText: "1Z999AA10123456784",
            sensitivity: .apiKey, sensitivityMaskedPreview: "•••• (hidden)",
            contentHash: "h5", byteSize: 18, deviceID: "d", sequenceNumber: 5
        )
        let index = HistoryIndex(items: [emDash, ups, yt, wa, secret])

        #expect(index.matching(HistoryCriteria(query: "em dash")) == [emDash.id])
        #expect(index.matching(HistoryCriteria(query: "ups")) == [ups.id])
        #expect(index.matching(HistoryCriteria(query: "youtube")) == [yt.id])
        #expect(index.matching(HistoryCriteria(query: "whatsapp")) == [wa.id])
    }

    @Test("CardEntityHintExtractor skips NSDataDetector on plain numbered clips while keeping real dates")
    func whenNumberedClipHasNoDateCue_thenNoEventHintIsExtracted() {
        #expect(CardEntityHintExtractor.extract(from: "Clip #0001 — meeting sample text for scroll performance") == nil)
        #expect(CardEntityHintExtractor.extract(from: "Order #44812 shipped") == nil)
        let event = CardEntityHintExtractor.extract(from: "Design Review Thu 3:00 PM")
        if case .eventDate = event {
            // Expected
        } else {
            Issue.record("Expected .eventDate for real calendar cue, got \(String(describing: event))")
        }
    }

    @Test("LinkDisplay scrubs query/userinfo before memoization and Ask recognizes new card terms")
    func whenLinkHasQueryAndUserinfo_thenParsedCleanlyAndAskRecognizesPasswordQueries() {
        let parsed = LinkDisplay.parse("https://user:pass@example.com/reset?token=supersecret#frag")
        #expect(parsed == LinkDisplay(host: "example.com", rest: "/reset"))
        #expect(LinkDisplay.parse("mailto:orders@copypesto.net") == nil)
        #expect(LinkDisplay.parse("?token=supersecret") == nil)
        #expect(LinkDisplay.parse("user:pass@example.com/reset?token=abc") == nil)

        let query = RuleBasedQueryInterpreter().interpret("passwords yesterday")
        #expect(query.sensitiveOnly)
        #expect(query.range == .yesterday)
        #expect(AskHeuristic.looksLikeQuestion("tracking numbers"))
        #expect(AskHeuristic.looksLikeQuestion("emails today"))
    }
}
