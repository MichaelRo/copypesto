// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Smart search @tokens and Ask grounding")
struct SearchTokenParserTests {
    @Test("built-in @tokens and from: app filters combine cleanly with free-text keywords")
    func whenQueryCombinesTokensAndText_thenAllFieldsParsed() {
        let parsed = SearchTokenParser.parse("@sensitive @code @today @red from:xcode api key")
        #expect(parsed.sensitiveOnly)
        #expect(parsed.types == [.code])
        #expect(parsed.dateFilter == .today)
        #expect(parsed.marks == [.red])
        #expect(parsed.appFilters == ["xcode"])
        #expect(parsed.text == "api key")
        #expect(parsed.hasStructuredFilters)
    }

    @Test("email addresses stay plain text and are never misparsed as @tokens")
    func whenQueryContainsEmail_thenKeptAsPlainText() {
        let parsed = SearchTokenParser.parse("alice@example.com")
        #expect(parsed.text == "alice@example.com")
        #expect(!parsed.hasStructuredFilters)
        #expect(parsed.tagPrefixes.isEmpty)
    }

    @Test("unknown @tokens remain tag/language prefixes and combine with keywords")
    func whenCustomTagCombinedWithKeyword_thenBothPreserved() {
        let parsed = SearchTokenParser.parse("@swift async await")
        #expect(parsed.tagPrefixes == ["swift"])
        #expect(parsed.text == "async await")
    }

    @Test("autocomplete hints appear while typing @, filter by prefix, and hide once exact or followed by space")
    func whenTypingAtToken_thenAutocompleteHintsMatchPrefix() {
        #expect(SearchTokenParser.autocompleteHints(for: "plain").isEmpty)
        #expect(!SearchTokenParser.autocompleteHints(for: "@").isEmpty)

        let senHints = SearchTokenParser.autocompleteHints(for: "api @sen")
        #expect(senHints.map(\.token) == ["@sensitive"])
        #expect(SearchTokenParser.applying(senHints[0], to: "api @sen") == "api @sensitive ")

        #expect(SearchTokenParser.autocompleteHints(for: "@sensitive").isEmpty)
        #expect(SearchTokenParser.autocompleteHints(for: "@sensitive ").isEmpty)
    }

    @Test("HistoryIndex filters @sensitive, @pinned, @code, @red, from:, and combined @lang + keyword")
    func whenHistoryIndexMatchesTokenQueries_thenReturnsExactClips() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        let secret = ClipboardItem(
            type: .text, sourceBundleID: "com.apple.Terminal", previewText: "sk-live-secret",
            sensitivity: .apiKey, sensitivityMaskedPreview: "API Key ••••",
            contentHash: "h1", byteSize: 14, deviceID: "mac", sequenceNumber: 1
        )
        secret.timestamp = now
        context.insert(secret)

        let swiftCode = ClipboardItem(
            type: .code, sourceBundleID: "com.apple.dt.Xcode", previewText: "func loadAsync() async {}",
            contentHash: "h2", byteSize: 25, deviceID: "mac", sequenceNumber: 2
        )
        swiftCode.timestamp = now.addingTimeInterval(-120)
        swiftCode.detectedLanguage = "swift"
        swiftCode.isPinned = true
        swiftCode.updateMetadata { $0.mark = .red }
        context.insert(swiftCode)

        let oldLink = ClipboardItem(
            type: .url, sourceBundleID: "com.apple.Safari", previewText: "https://copypesto.net",
            contentHash: "h3", byteSize: 21, deviceID: "mac", sequenceNumber: 3
        )
        oldLink.timestamp = now.addingTimeInterval(-86_400 * 10)
        context.insert(oldLink)
        try context.save()

        let items = try context.fetch(FetchDescriptor<ClipboardItem>())
        let index = HistoryIndex(items: items)

        #expect(index.matching(HistoryCriteria(query: "@sensitive", now: now)) == [secret.id])
        #expect(index.matching(HistoryCriteria(query: "@pinned @code", now: now)) == [swiftCode.id])
        #expect(index.matching(HistoryCriteria(query: "@red", now: now)) == [swiftCode.id])
        #expect(index.matching(HistoryCriteria(query: "@swift async", now: now)) == [swiftCode.id])
        #expect(index.matching(HistoryCriteria(query: "from:safari @link", now: now)) == [oldLink.id])
        #expect(index.matching(HistoryCriteria(query: "@today @link", now: now)).isEmpty)
        #expect(index.matching(HistoryCriteria(query: "@today @code", now: now)) == [swiftCode.id])
    }

    @Test("KeyboardMenu supports @tokens combined with keywords")
    func whenKeyboardSearchesWithTokens_thenFiltersEntries() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let pinnedLink = QuickInsertEntry(
            id: UUID(), section: .pinned, kind: .url, title: "Docs", text: "https://copypesto.net/docs",
            expandsOnInsert: false, date: now, sourceBundleID: "com.apple.Safari"
        )
        let note = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "Docs note", text: "plain docs",
            expandsOnInsert: false, date: now.addingTimeInterval(-86_400 * 5), sourceBundleID: "com.apple.Notes"
        )
        let set = QuickInsertSet(
            createdAt: now, entries: [pinnedLink, note], collections: [],
            keyboardEnabled: true, isLocked: false
        )
        let menu = KeyboardMenu(hasFullAccess: true, now: now) { set }

        #expect(menu.entries(matching: "@link docs", now: now).map(\.id) == [pinnedLink.id])
        #expect(menu.entries(matching: "@pinned", now: now).map(\.id) == [pinnedLink.id])
        #expect(menu.entries(matching: "from:notes", now: now).map(\.id) == [note.id])
        #expect(menu.entries(matching: "@today", now: now).map(\.id) == [pinnedLink.id])
    }

    @Test("Ask Pesto preserves bare filler words like 'copy' instead of wiping or hallucinating Clipboard/Text")
    func whenAskingBareCopy_thenPreservesLiteralCopyAndRejectsHallucinations() {
        let rules = RuleBasedQueryInterpreter()
        let deterministic = rules.interpret("copy")
        #expect(deterministic == AskPestoQuery(keywords: "copy", types: [], range: .all))

        // Reproduce iOS bug: LLM turned "copy" into keywords: "Clipboard".
        let hallucinatedClipboard = AskPestoQuery(keywords: "Clipboard", types: [], range: .all)
        let groundedIOS = OnDeviceQueryInterpreter.ground(
            hallucinatedClipboard, against: "copy", deterministic: deterministic
        )
        #expect(groundedIOS == AskPestoQuery(keywords: "copy", types: [], range: .all))

        // Reproduce macOS bug: LLM turned "copy" into types: [.text] with empty keywords.
        let hallucinatedText = AskPestoQuery(keywords: "", types: [.text], range: .all)
        let groundedMac = OnDeviceQueryInterpreter.ground(
            hallucinatedText, against: "copy", deterministic: deterministic
        )
        #expect(groundedMac == AskPestoQuery(keywords: "copy", types: [], range: .all))
    }

    @Test("OnDeviceQueryInterpreter.ground strips filterWords in any language and keeps single-word types")
    func whenLLMReturnsFilterWordsInAnyLanguage_thenGroundingStripsThemAndKeepsNonTextSingleWordType() {
        let rules = RuleBasedQueryInterpreter()
        let question = "תמונות מהשבוע האחרון"
        let deterministic = rules.interpret(question)
        let llmEcho = AskPestoQuery(keywords: "תמונות", types: [.image], range: .week)

        let grounded = OnDeviceQueryInterpreter.ground(
            llmEcho,
            against: question,
            deterministic: deterministic,
            filterWords: ["תמונות", "מהשבוע", "האחרון"]
        )
        #expect(grounded == AskPestoQuery(keywords: "", types: [.image], range: .week))

        // Lemma/prefix stem matching in filterWords strips inflected tokens like "מהשבוע" or French "d'hier".
        let llmWithRealKeyword = AskPestoQuery(keywords: "תמונות מהשבוע קפה", types: [.image], range: .week)
        let groundedCoffee = OnDeviceQueryInterpreter.ground(
            llmWithRealKeyword,
            against: "תמונות קפה מהשבוע האחרון",
            deterministic: rules.interpret("תמונות קפה מהשבוע האחרון"),
            filterWords: ["תמונות", "שבוע", "האחרון"]
        )
        #expect(groundedCoffee == AskPestoQuery(keywords: "קפה", types: [.image], range: .week))

        let frenchEcho = AskPestoQuery(keywords: "photos d'hier facture", types: [.image], range: .yesterday)
        let groundedFrench = OnDeviceQueryInterpreter.ground(
            frenchEcho,
            against: "photos d'hier facture",
            deterministic: rules.interpret("photos d'hier facture"),
            filterWords: ["photos", "hier"]
        )
        #expect(groundedFrench == AskPestoQuery(keywords: "facture", types: [.image], range: .yesterday))

        // Single-word non-English type query keeps its non-.text clip kind (unlike hallucinated `.text` on "copy").
        let singleWordImage = AskPestoQuery(keywords: "", types: [.image], range: .all)
        let groundedSingle = OnDeviceQueryInterpreter.ground(
            singleWordImage,
            against: "תמונות",
            deterministic: rules.interpret("תמונות"),
            filterWords: ["תמונות"]
        )
        #expect(groundedSingle == AskPestoQuery(keywords: "", types: [.image], range: .all))

        // Short/ASCII filter words must never strip unrelated content words via substring overlap.
        let installQuery = OnDeviceQueryInterpreter.ground(
            AskPestoQuery(keywords: "install holiday curl decode", types: [.url], range: .today),
            against: "show all links from today about install holiday curl decode",
            deterministic: rules.interpret("show all links from today about install holiday curl decode"),
            filterWords: ["all", "day", "url", "code", "past"]
        )
        #expect(installQuery.keywords == "install holiday curl decode")

        let hebrewDistinct = OnDeviceQueryInterpreter.ground(
            AskPestoQuery(keywords: "סיום", types: [.image], range: .today),
            against: "תמונות יום סיום",
            deterministic: rules.interpret("תמונות יום סיום"),
            filterWords: ["תמונות", "יום"]
        )
        #expect(hebrewDistinct.keywords == "סיום")
    }

    @Test("Ask Pesto understands sensitive and remote filters and does not hijack @token syntax")
    func whenAskingSensitiveOrAtToken_thenMapsFiltersCleanly() {
        let rules = RuleBasedQueryInterpreter()
        let sensitive = rules.interpret("my sensitive clips today")
        #expect(sensitive.sensitiveOnly)
        #expect(sensitive.range == .today)

        let remote = rules.interpret("links synced from remote today")
        #expect(remote.remoteOnly)
        #expect(remote.types == [.url])
        #expect(remote.range == .today)

        #expect(!AskHeuristic.looksLikeQuestion("@sensitive"))
        #expect(!AskHeuristic.looksLikeQuestion("@code today"))
        #expect(AskHeuristic.looksLikeQuestion("sensitive clips"))
    }

    @Test("FallbackQueryInterpreter still strips filler keywords when filters matched")
    func whenLLMReturnsFillerKeywordWithFilter_thenFallbackStripsFiller() async {
        struct StubPrimary: QueryInterpreting {
            let reply: AskPestoQuery
            func interpret(_: String) async throws -> AskPestoQuery {
                reply
            }
        }
        let primary = StubPrimary(reply: AskPestoQuery(keywords: "copied", types: [.url], range: .today))
        let interpreter = FallbackQueryInterpreter(primary: primary)
        let result = await interpreter.interpret("links I copied today")
        #expect(result.types == [.url])
        #expect(result.range == .today)
        #expect(result.keywords.isEmpty)
    }

    @Test("KeyboardMenu filters @remote accurately and fails closed on unsupported @sensitive/@red tokens")
    func whenKeyboardSearchesRemoteOrUnsupportedTokens_thenFiltersCleanly() {
        let now = Date()
        let local = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "Local", text: "local note",
            expandsOnInsert: false, fromAnotherDevice: false, date: now, sourceBundleID: "com.apple.Notes"
        )
        let remote = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "Remote", text: "mac note",
            expandsOnInsert: false, fromAnotherDevice: true, date: now, sourceBundleID: "com.apple.Safari"
        )
        let set = QuickInsertSet(
            createdAt: now, entries: [local, remote], collections: [],
            keyboardEnabled: true, isLocked: false
        )
        let menu = KeyboardMenu(hasFullAccess: true, now: now) { set }

        #expect(menu.entries(matching: "@remote", now: now).map(\.id) == [remote.id])
        #expect(menu.entries(matching: "@sensitive", now: now).isEmpty)
        #expect(menu.entries(matching: "@red", now: now).isEmpty)
        #expect(SearchTokenParser.parse("@").tagPrefixes.isEmpty)
    }

    @MainActor
    @Test("HistoryIndex drops pure-token matches when locked, caps huge token bursts, and preserves secret mask")
    func whenHistoryIndexLockedOrFloodedOrSecret_thenSecurityAndPerformanceHold() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = container.mainContext
        let secret = ClipboardItem(
            type: .text,
            previewText: "••••9999",
            sensitivity: .apiKey,
            contentHash: "sec-tok-1",
            byteSize: 28,
            deviceID: "local",
            sequenceNumber: 1
        )
        let sealed = try BlobEncryption().encrypt(Data("super-secret-plaintext-value".utf8))
        secret.blob = ClipboardBlob(
            encryptedData: sealed.ciphertext,
            nonceData: sealed.nonce,
            mimeType: "public.utf8-plain-text"
        )
        context.insert(secret)
        try context.save()

        var index = HistoryIndex(items: [secret])
        // @sensitive matches the masked secret, but combining with its hidden plaintext never leaks it.
        #expect(index.matching(HistoryCriteria(query: "@sensitive")) == [secret.id])
        #expect(index.matching(HistoryCriteria(query: "@sensitive plaintext")).isEmpty)

        // Flooding thousands of @ tokens is bounded and fast.
        let flooded = (0..<2000).map { "@tok\($0)" }.joined(separator: " ")
        #expect(SearchTokenParser.parse(flooded).tagPrefixes.count <= 32)
        #expect(index.matching(HistoryCriteria(query: flooded)).isEmpty)

        // Once search text is dropped on History Lock, even pure-token queries return empty.
        index.dropSearchText()
        #expect(index.matching(HistoryCriteria(query: "@sensitive")).isEmpty)
    }
}
