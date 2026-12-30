// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore
@testable import PestoCoreNetworking

@Suite("Wave 1 Core Remediation")
struct Wave1CoreRemediationTests {
    // MARK: - D6 & D16: Curly-Quote JSON, Shell, SQL, Snippet Hijack, App Links, Hostnames & Bonus Faces

    @Test("when curly-quote JSON is classified and parsed, then it becomes JSON without mutating raw text")
    func whenCurlyQuoteJSON_thenClassifiedAndFormatted() {
        let singleLine = #"{ “aba”: “ima” }"#
        let multiLine = "{\n  “Aba”: “ima”\n}"

        for sample in [singleLine, multiLine] {
            let classified = ContentClassifier.classify(text: sample)
            #expect(classified.type == .code)
            #expect(classified.detectedLanguage == "json")

            let specimen = CodeCardSpecimen.parse(sample, language: "json")
            if case let .jsonObject(pairs, totalKeys) = specimen {
                #expect(totalKeys == 1)
                #expect(pairs.first?.value == "ima")
            } else {
                Issue.record("Expected .jsonObject for \(sample), got \(specimen)")
            }

            let formatted = JSONDocument.formatted(sample)
            #expect(formatted != nil)
            #expect(formatted?.contains("\"ima\"") == true)
            #expect(formatted?.contains("“") == false)
        }

        // Prose in braces must still fail closed.
        #expect(ContentClassifier.classify(text: "{ “hello” }").type == .text)
        #expect(ContentClassifier.classify(text: "{ key: “val” }").type == .text)
    }

    @Test("when December 29 shell, SQL, and snippet examples are classified, then each gets its vetted face")
    func whenDecember29ShellAndSQLExamplesClassified_thenExpectedFaces() {
        // #1: PESTO_REPLACE=1 make run -> shell CLI
        let ex1 = ContentClassifier.classify(text: "PESTO_REPLACE=1 make run")
        #expect(ex1.type == .code && ex1.detectedLanguage == "shell")
        if case let .cli(cmds) = CodeCardSpecimen.parse("PESTO_REPLACE=1 make run", language: "shell") {
            #expect(cmds.first?.binary == "PESTO_REPLACE=1 make")
            #expect(cmds.first?.arguments == "run")
        } else {
            Issue.record("Expected .cli for ex1")
        }

        // #2 & #4: {{Function.JQ(...)}} -> stay .text, NOT snippet, NOT magnified 18pt headline
        let ex2 = #"{{Function.JQ({"n": 5}, ".n + 1")}}"#
        let ex4 = #"{{Function.JQ({"id": 21392098239096206, "name": "x"}, ".id + 1")}}"#
        #expect(ContentClassifier.classify(text: ex2).type == .text)
        #expect(ContentClassifier.classify(text: ex4).type == .text)
        #expect(!SnippetSyntax.containsValidPlaceholder(in: ex2))
        #expect(!SnippetSyntax.containsValidPlaceholder(in: ex4))
        #expect(ShortTextSpecimen.parse(ex2) == nil)
        #expect(SnippetSyntax.containsValidPlaceholder(in: "Hi {{Name default=\"friend\"}}"))
        #expect(SnippetSyntax.containsValidPlaceholder(in: "Today is {{date}}"))

        // #3: curl -fsSL ... | sh -> shell CLI (NEVER disguised as benign .httpRequest GET!)
        let ex3 = "curl -fsSL https://ollama.com/install.sh | sh"
        let ex3Class = ContentClassifier.classify(text: ex3)
        #expect(ex3Class.type == .code && ex3Class.detectedLanguage == "shell")
        let ex3Spec = CodeCardSpecimen.parse(ex3, language: "shell")
        if case let .cli(cmds) = ex3Spec {
            #expect(cmds.first?.binary == "curl")
            #expect(cmds.first?.arguments.contains("| sh") == true)
        } else {
            Issue.record("CRITICAL: curl | sh must render as .cli, not \(ex3Spec)")
        }

        // Plain curl without shell pipe still renders as .httpRequest.
        let plainCurl = "curl -fsSL https://ollama.com/install.sh"
        if case .httpRequest = CodeCardSpecimen.parse(plainCurl, language: "shell") {
            // ok
        } else {
            Issue.record("Expected plain curl to remain .httpRequest")
        }

        // #6: BEGIN READ ONLY; -> SQL
        let ex6 = ContentClassifier.classify(text: "BEGIN READ ONLY;")
        #expect(ex6.type == .code && ex6.detectedLanguage == "sql")
        #expect(ContentClassifier.classify(text: "begin reading only when ready").type == .text)
    }

    @Test("when December 29 app link, backtick shell, hostname, and Slack examples run, then each gets its vetted face")
    func whenDecember29LinksAndBacktickExamplesClassified_thenExpectedFaces() {
        // #7: obsidian://open?vault=Brain&file=00-Inbox%2FPesto%2030%20novembe -> .text + .appLink
        let ex7 = "obsidian://open?vault=Brain&file=00-Inbox%2FPesto%2030%20novembe"
        #expect(ContentClassifier.classify(text: ex7).type == .text)
        if case let .appLink(appName, scheme, target, _) = ShortTextSpecimen.parse(ex7) {
            #expect(appName == "Obsidian")
            #expect(scheme == "obsidian")
            #expect(target == "Brain \u{203A} Pesto 30 novembe")
        } else {
            Issue.record("Expected .appLink for ex7")
        }
        // Dangerous / unknown schemes must NOT become appLink.
        if case .appLink = ShortTextSpecimen.parse("javascript:alert(1)") {
            Issue.record("javascript: must not become .appLink")
        }
        if case .appLink = ShortTextSpecimen.parse("otpauth://totp/Example:alice?secret=JBSWY3DPEHPK3PXP") {
            Issue.record("otpauth:// must not become .appLink")
        }

        // #8: make build-mobile-device DEVICE="Alex’s iPhone" -> shell
        let ex8 = #"make build-mobile-device DEVICE="Alex’s iPhone""#
        #expect(ContentClassifier.classify(text: ex8) == .init(type: .code, detectedLanguage: "shell"))

        // #9 & #10: backtick-wrapped shell commands -> shell + clean CLI + ShellCommandCleaner strips backticks
        let ex9 = "`xcrun devicectl device install app --device \"<UDID>\" .build/Debug-iphoneos/Pesto.app`"
        let ex10 = "`python3 -c 'import os; os.write(1, os.environ.get(\"API_TOKEN\", \"\").encode())' | pbcopy`"
        #expect(ContentClassifier.classify(text: ex9) == .init(type: .code, detectedLanguage: "shell"))
        #expect(ContentClassifier.classify(text: ex10) == .init(type: .code, detectedLanguage: "shell"))
        #expect(ShellCommandCleaner.cleaned(ex9)?.hasPrefix("xcrun ") == true)
        #expect(ShellCommandCleaner.cleaned(ex10)?.hasPrefix("python3 ") == true)

        // #11: usea1-hyper-automate-int.example.net -> .text (NEVER .url!) + .hostname
        let ex11 = "usea1-hyper-automate-int.example.net"
        #expect(ContentClassifier.classify(text: ex11).type == .text)
        if case let .hostname(sub, domain) = ShortTextSpecimen.parse(ex11) {
            #expect(sub == "usea1-hyper-automate-int")
            #expect(domain == "example.net")
        } else {
            Issue.record("Expected .hostname for ex11")
        }
        // Filenames must NOT match hostname.
        #expect(ShortTextSpecimen.parse("README.md") != .hostname(subdomain: nil, domain: "README.md"))
        #expect(ShortTextSpecimen.parse("install.sh") != .hostname(subdomain: nil, domain: "install.sh"))

        // #12: cd /app -> shell, while English prose fails closed
        #expect(ContentClassifier.classify(text: "cd /app") == .init(type: .code, detectedLanguage: "shell"))
        #expect(ContentClassifier.classify(text: "cd player").type == .text)
        #expect(ContentClassifier.classify(text: "make sure you call mom").type == .text)
        #expect(ContentClassifier.classify(text: "git status.").type == .text)

        // #13: Enterprise Slack URL -> Slack Channel with workspace + channel ID
        let ex13 = "https://acme.enterprise.slack.com/archives/C0CUYE836HL"
        let display13 = LinkDisplay.parse(ex13)
        #expect(display13 != nil)
        let shape13 = LinkShape.parse(host: display13?.host ?? "", path: display13?.rest ?? "")
        if case let .slackLink(workspace, channelID, detail, ts) = shape13 {
            #expect(workspace == "acme")
            #expect(channelID == "C0CUYE836HL")
            #expect(detail == "Channel")
            #expect(ts == nil)
        } else {
            Issue.record("Expected .slackLink for Enterprise Grid URL, got \(shape13)")
        }
    }

    @Test("when bonus technical specimens are parsed, then path, ISO, cron, Git SSH, checksum, and IPv6 work")
    func whenBonusSpecimensParsed_thenRecognizedCleanly() {
        if case let .filePath(base, parent, isDir) = ShortTextSpecimen
            .parse("/Users/alex/Projects/copypesto/Package.swift")
        {
            #expect(base == "Package.swift")
            #expect(parent == "/Users/alex/Projects/copypesto")
            #expect(!isDir)
        } else {
            Issue.record("Expected .filePath")
        }

        if case let .isoTimestamp(ts, orig) = ShortTextSpecimen.parse("2026-12-29T20:46:53Z") {
            #expect(ts > 1_700_000_000)
            #expect(orig == "2026-12-29T20:46:53Z")
        } else {
            Issue.record("Expected .isoTimestamp")
        }

        if case let .cron(expr, summary) = ShortTextSpecimen.parse("0 9 * * 1-5") {
            #expect(expr == "0 9 * * 1-5")
            #expect(summary == "Weekdays at 09:00")
        } else {
            Issue.record("Expected .cron")
        }
        #expect(ShortTextSpecimen.parse("1 2 3 4 5") != .cron(expression: "1 2 3 4 5", summary: ""))

        let sshSpecimen = CardSpecimen.decide(CardSpecimenInput(
            type: .text, text: "git@github.com:example/copypesto.git", isConcealed: false
        ))
        if case let .hostFirstLink(_, .repository(host, owner, repo, detail)) = sshSpecimen {
            #expect(host == "github.com")
            #expect(owner == "example")
            #expect(repo == "copypesto")
            #expect(detail == "SSH")
        } else {
            Issue.record("Expected Git SSH .repository, got \(sshSpecimen)")
        }

        let sha = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        if case let .checksum(algo, prefix, suffix) = ShortTextSpecimen.parse(sha) {
            #expect(algo == "SHA-256")
            #expect(prefix == "e3b0c442")
            #expect(suffix == "7852b855")
        } else {
            Issue.record("Expected .checksum for SHA-256")
        }

        if case let .ipAddress(addr, suffix) = ShortTextSpecimen.parse("fe80::1/64") {
            #expect(addr == "fe80::1")
            #expect(suffix == "/64")
        } else {
            Issue.record("Expected .ipAddress for IPv6")
        }
    }

    // MARK: - D14: Slack Timestamp/Thread & Spotify UA + v3 Self-Healing

    @Test("when Slack archive and thread URLs are parsed, then timestamps and threads are extracted safely")
    func whenSlackArchiveAndThreadParsed_thenDistinguished() throws {
        let msgURL = "https://acme.slack.com/archives/C0D0NUN615W/p1798060541314909"
        let threadURL = "https://acme.slack.com/archives/G0D0NUN615W/p1798060541314909?thread_ts=1798060541.314909&cid=G0D0NUN615W"

        #expect(!LinkDisplay.isSlackThread(in: msgURL))
        #expect(LinkDisplay.isSlackThread(in: threadURL))

        let d1 = try #require(LinkDisplay.parse(msgURL))
        let d2 = try #require(LinkDisplay.parse(threadURL))
        #expect(!d2.rest.contains("thread_ts"))

        let s1 = CardSpecimen.linkShape(host: d1.host, path: d1.rest, isSlackThread: false)
        let s2 = CardSpecimen.linkShape(host: d2.host, path: d2.rest, isSlackThread: true)
        if case let .slackLink(ws1, ch1, det1, ts1) = s1 {
            #expect(ws1 == "acme")
            #expect(ch1 == "C0D0NUN615W")
            #expect(det1 == "Message")
            #expect(ts1 == 1_798_060_541)
        } else {
            Issue.record("Expected .slackLink message, got \(s1)")
        }
        if case let .slackLink(_, ch2, det2, ts2) = s2 {
            #expect(ch2 == "G0D0NUN615W")
            #expect(det2 == "Thread")
            #expect(ts2 == 1_798_060_541)
        } else {
            Issue.record("Expected .slackLink thread, got \(s2)")
        }
    }

    @Test("when Spotify URL metadata is fetched and cached, then non-browser UA, og:description, and v3 self-heal work")
    func whenSpotifyMetadataParsed_thenComposedAndSelfHealed() throws {
        let trackURL = try #require(URL(string: "https://open.spotify.com/track/1hPyp13B8rWWxAduMcPsdM"))
        let otherURL = try #require(URL(string: "https://example.com/article"))
        #expect(URLMetadataFetcher.userAgent(for: trackURL) == URLMetadataFetcher.ssrCompatibleUserAgent)
        #expect(URLMetadataFetcher.userAgent(for: otherURL) == URLMetadataFetcher.defaultUserAgent)

        let html = """
        <html><head>
        <meta property="og:site_name" content="Spotify"/>
        <meta property="og:title" content="Bohemian Rhapsody"/>
        <meta property="og:description" content="Queen · A Night at the Opera · Song · 1975"/>
        </head></html>
        """
        let meta = URLMetadataFetcher.scanHeadMetadata(in: html)
        let composed = URLMetadataFetcher.extractTitle(from: meta, pageURL: trackURL)
        #expect(composed == "Bohemian Rhapsody — Queen · 1975")

        #expect(ClipboardItem.isPoisonedSpotifyShell(title: "Spotify – Web Player", hasImage: false))
        #expect(!ClipboardItem.isPoisonedSpotifyShell(title: "Spotify – Web Player", hasImage: true))
        #expect(!ClipboardItem.isPoisonedSpotifyShell(title: "Bohemian Rhapsody — Queen · 1975", hasImage: false))

        // Verify v2 poisoned entry is evicted by v3 LinkPreviewCache on read.
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let cache = LinkPreviewCache(fileURL: tempDir.appendingPathComponent("meta.sealed"))
        cache.store(
            LinkPreviewCache.Entry(
                title: "Spotify – Web Player", siteName: "Spotify", faviconData: nil, ogImageData: nil,
                isNegative: false, schemaVersion: 2
            ),
            for: trackURL
        )
        #expect(cache.entry(for: trackURL) == nil)
    }

    // MARK: - D17: Smart ClipJoin Separator

    @Test("when ClipJoin joins single-line vs multi-line clips, then separator adapts between single and blank line")
    func whenClipJoinRuns_thenAdaptsSeparator() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let a = ClipboardItem(
            type: .text, previewText: "alpha", contentHash: "h1", byteSize: 5, deviceID: "d", sequenceNumber: 1
        )
        let b = ClipboardItem(
            type: .text, previewText: "beta\n", contentHash: "h2", byteSize: 5, deviceID: "d", sequenceNumber: 2
        )
        let c = ClipboardItem(
            type: .text, previewText: "line1\nline2", contentHash: "h3", byteSize: 11, deviceID: "d", sequenceNumber: 3
        )
        context.insert(a)
        context.insert(b)
        context.insert(c)

        let singleJoined = ClipJoin.join([a, b])
        #expect(singleJoined?.text == "alpha\nbeta\n")

        let multiJoined = ClipJoin.join([a, c])
        #expect(multiJoined?.text == "alpha\n\nline1\nline2")
    }

    // MARK: - D5-Core: QuickInsertMenu & KeyboardMenu Filters

    @Test("when QuickInsertMenu searches with tokens, filters, and Hebrew niqqud, then results match safely")
    func whenQuickInsertMenuFilters_thenMatchesAccurately() {
        let now = Date()
        let entries: [QuickInsertEntry] = [
            QuickInsertEntry(
                id: UUID(), section: .recent, kind: .url, title: "Docs", text: "https://copypesto.net",
                expandsOnInsert: false, fromAnotherDevice: true, date: now,
                source: "Safari", sourceIsThisDevice: false, sourceBundleID: "com.apple.Safari"
            ),
            QuickInsertEntry(
                id: UUID(), section: .pinned, kind: .code, title: "שָׁלוֹם", text: "let total = 1",
                expandsOnInsert: false, fromAnotherDevice: false, date: now.addingTimeInterval(-60),
                source: "Xcode", sourceIsThisDevice: true, sourceBundleID: "com.apple.dt.Xcode"
            )
        ]
        let set = QuickInsertSet(
            createdAt: now, entries: entries, collections: [], returnsAfterInsert: true,
            autoFillEnabled: true, asksWithModel: true
        )
        let menu = QuickInsertMenu(set: set, now: now)
        #expect(menu.asksWithModel)
        #expect(menu.availableKinds == [.url, .code])
        #expect(menu.hasRemoteEntries)
        #expect(menu.groups(matching: "@link from:safari", now: now).first?.entries.count == 1)
        #expect(menu.groups(matching: "שלום", now: now).first?.entries.count == 1)
        #expect(menu.groups(matching: "@sensitive", now: now).isEmpty)
        #expect(menu.groups(keywords: "", types: [], range: .all, remoteOnly: true, now: now).first?.entries.count == 1)
        #expect(menu.groups(keywords: "", types: [], range: .all, sensitiveOnly: true, now: now).isEmpty)

        // KeyboardMenu also honors remoteOnly/sensitiveOnly and matches `from:` against entry.source.
        let kb = KeyboardMenu(hasFullAccess: true, now: now, loadSet: { set })
        #expect(kb.entries(matching: "from:xcode", now: now).count == 1)
        #expect(kb.entries(keywords: "", types: [], range: .all, remoteOnly: true, now: now).count == 1)
        #expect(kb.entries(keywords: "", types: [], range: .all, sensitiveOnly: true, now: now).isEmpty)
    }

    // MARK: - D3: CollectionOrder Top-Insert After Manual Reorder

    @Test("when a clip is added to a manually ordered collection, then unplaced clips sort at top newest first")
    func whenAddingToManuallyOrderedCollection_thenPlacedAtTop() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let boardID = UUID()
        let first = ClipboardItem(
            type: .text, previewText: "old1", contentHash: "c1", byteSize: 4, deviceID: "d", sequenceNumber: 1
        )
        first.timestamp = Date(timeIntervalSince1970: 100)
        first.collectionID = boardID
        first.collectionOrder = 0
        let second = ClipboardItem(
            type: .text, previewText: "old2", contentHash: "c2", byteSize: 4, deviceID: "d", sequenceNumber: 2
        )
        second.timestamp = Date(timeIntervalSince1970: 200)
        second.collectionID = boardID
        second.collectionOrder = 1
        let addedOlder = ClipboardItem(
            type: .text, previewText: "new-older", contentHash: "c3", byteSize: 9, deviceID: "d", sequenceNumber: 3
        )
        addedOlder.timestamp = Date(timeIntervalSince1970: 300)
        addedOlder.collectionID = boardID
        let addedNewer = ClipboardItem(
            type: .text, previewText: "new-newer", contentHash: "c4", byteSize: 9, deviceID: "d", sequenceNumber: 4
        )
        addedNewer.timestamp = Date(timeIntervalSince1970: 400)
        addedNewer.collectionID = boardID
        context.insert(first)
        context.insert(second)
        context.insert(addedOlder)
        context.insert(addedNewer)
        try context.saveOrRollback()

        let sorted = CollectionOrder.sorted([first, second, addedOlder, addedNewer])
        #expect(sorted.map(\.id) == [addedNewer.id, addedOlder.id, first.id, second.id])
    }

    // MARK: - X1 & I3-core: ThumbnailCache Byte Cost & Selective PreviewTextCache Eviction

    @Test("when PreviewTextCache evicts specific IDs, then unrelated cached clips stay resident")
    func whenSelectiveEvictionRuns_thenUnrelatedClipsRemainCached() {
        let cache = PreviewTextCache(capacity: 100)
        let id1 = UUID()
        let id2 = UUID()
        let nonce = Data(repeating: 7, count: 12)
        var decryptCount1 = 0
        var decryptCount2 = 0
        _ = cache.text(id: id1, nonce: nonce) { decryptCount1 += 1
            return "one"
        }
        _ = cache.text(id: id2, nonce: nonce) { decryptCount2 += 1
            return "two"
        }
        cache.remove(ids: [id1])
        _ = cache.text(id: id1, nonce: nonce) { decryptCount1 += 1
            return "one"
        }
        _ = cache.text(id: id2, nonce: nonce) { decryptCount2 += 1
            return "two"
        }
        #expect(decryptCount1 == 2)
        #expect(decryptCount2 == 1)
    }

    // MARK: - P0.1: StoreMutationGate Concurrent Delete vs Snapshot Read

    @Test("when StoreMutationGate serializes concurrent deletes and snapshot reads, then generation advances")
    func whenConcurrentDeletesAndReadsRun_thenSerializedCleanly() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())
        var ids: [UUID] = []
        for i in 0..<40 {
            let itemID = UUID()
            let capture = PasteboardCapture.text("wave1-stress-\(i)")
            try await service.ingest(capture, preferredItemID: itemID)
            ids.append(itemID)
        }
        let idsToDelete = ids
        let startGen = StoreMutationGate.generation(for: container)
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for id in idsToDelete {
                    _ = try? await service.deleteItems(ids: [id], reason: .user, recordsUndo: false)
                }
            }
            group.addTask {
                for _ in 0..<30 {
                    _ = try? QuickInsertSelection.set(in: container, now: .now)
                }
            }
        }
        #expect(StoreMutationGate.generation(for: container) > startGen)
    }
}

@Suite("Wave 1-2 Audit Regressions")
struct Wave1AuditRegressionTests {
    @Test("when security audit edge cases are tested, then prefilters and curl RCE guards fail closed")
    func whenSecurityAuditEdgeCasesRun_thenAllFailClosed() {
        // #1: 13-char sk- key and short 8-15 char eyJ JWT embedded in text must NOT be skipped by prefilter.
        #expect(SensitiveContentDetector.detectAnywhere(in: "my key is sk-1234567890") != nil)
        #expect(SensitiveContentDetector.detectAnywhere(in: "jwt: eyJ0eXAi.e30.ab") != nil)

        // #2: 50-100 KB Markdown document containing a password line must still be detected by detectAnywhere.
        let markdownHeader = "# Notes\n" + String(repeating: "- item line padding text\n", count: 2200)
        let docWithSecret = markdownHeader + "\npassword: super_secret_value_123\n"
        #expect(docWithSecret.utf8.count > 50_000 && docWithSecret.utf8.count < 100_000)
        #expect(SensitiveContentDetector.detectAnywhere(in: docWithSecret) != nil)

        // #3: Background `&`, double-backslash `\\` newline, ANSI-C `$'...'`, and unbalanced quotes never render as GET.
        let rceSamples = [
            "curl https://example.com/health & rm -rf ~",
            "curl https://example.com/ok \\\\\nrm -rf ~",
            "curl https://example.com/ok $'a\\'' ; rm -rf ~ #'",
            "curl https://example.com/ok 'unterminated"
        ]
        for sample in rceSamples {
            let spec = CodeCardSpecimen.parse(sample, language: "shell")
            if case .httpRequest = spec {
                Issue.record("CRITICAL: shell injection sample disguised as .httpRequest: \(sample)")
            }
        }

        // #4: Quoted paths/URLs classify as shell; inline Markdown code does not trigger ShellCommandCleaner.
        #expect(ContentClassifier.classify(text: "curl 'https://api.example.com/v1?a=1'").detectedLanguage == "shell")
        #expect(ContentClassifier.classify(text: #"cd "/Users/alex/My Folder""#).detectedLanguage == "shell")
        #expect(ShellCommandCleaner.cleaned("`UserDefaults`") == nil)

        // #5: TemplateExpander & SnippetSyntax align on {{Function.JQ(...)}} and long input:/choice: labels.
        #expect(!TemplateExpander.containsPlaceholders(#"{{Function.JQ({"n": 5}, ".n + 1")}}"#))
        let longLabel = String(repeating: "a", count: 58)
        #expect(SnippetSyntax.containsValidPlaceholder(in: "{{input:\(longLabel)}}"))
        #expect(SnippetSyntax.containsValidPlaceholder(in: "{{choice:\(longLabel) options=a,b}}"))

        // #6: Short structured password lines (5-7 bytes) in Markdown still detected.
        let mdPwd = "# Config\n- note\npwd=123\n"
        #expect(SensitiveContentDetector.detectAnywhere(in: mdPwd) != nil)
    }

    @Test("when Core audit regressions are tested, then curl contentShape and Ask image-only filter behave cleanly")
    func whenCoreAuditRegressionsRun_thenAllPass() throws {
        // #1: Ask Pesto image-only or file-only type filter in QuickInsertMenu returns empty (never all clips).
        let now = Date()
        let entry = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "Hello", text: "Hello world",
            expandsOnInsert: false, fromAnotherDevice: false, date: now
        )
        let set = QuickInsertSet(
            createdAt: now, entries: [entry], collections: [], returnsAfterInsert: true, autoFillEnabled: true
        )
        let menu = QuickInsertMenu(set: set, now: now)
        #expect(menu.groups(keywords: "", types: [.image], range: .all, now: now).isEmpty)
        #expect(menu.groups(keywords: "", types: [.file], range: .all, now: now).isEmpty)

        // #2: Newly classified shell curl clip still matches `.contentShape == "curl"` smart collection.
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let curlClip = ClipboardItem(
            type: .code, previewText: "curl https://api.example.com/health", contentHash: "curl1",
            byteSize: 35, deviceID: "d", sequenceNumber: 1
        )
        curlClip.detectedLanguage = "shell"
        context.insert(curlClip)
        let curlRule = PredicateRuleSet(
            combinator: .and,
            groups: [.init(combinator: .and, rules: [.init(field: .contentShape, op: .equals, value: .string("curl"))])]
        )
        #expect(curlRule.matches(curlClip))

        // #3: Legacy aadBound == false image blob still decrypts via QuickInsertThumbStore.wanted.
        let oneByOnePNG = Data([
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
            0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
            0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
            0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
            0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
            0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82
        ])
        let legacyEnv = try BlobEncryption().encrypt(oneByOnePNG, associatedData: nil)
        let legacyItem = ClipboardItem(
            type: .image, previewText: "", contentHash: "legacy1",
            byteSize: oneByOnePNG.count, deviceID: "d", sequenceNumber: 2
        )
        let legacyBlob = ClipboardBlob(
            encryptedData: legacyEnv.ciphertext, nonceData: legacyEnv.nonce,
            mimeType: "public.png"
        )
        legacyBlob.aadBound = false
        legacyItem.blob = legacyBlob
        context.insert(legacyItem)
        context.insert(legacyBlob)
        try context.saveOrRollback()
        let imgEntry = QuickInsertEntry(
            id: legacyItem.id, section: .recent, kind: .image, title: "", text: "",
            expandsOnInsert: false, fromAnotherDevice: false, date: now, thumbnailRevision: "v1"
        )
        let imgSet = QuickInsertSet(
            createdAt: now, entries: [imgEntry], collections: [], returnsAfterInsert: true, autoFillEnabled: true
        )
        let wanted = QuickInsertThumbStore.wanted(for: imgSet, in: context)
        #expect(wanted.count == 1)
        #expect(wanted[0].make() != nil)
    }
}
