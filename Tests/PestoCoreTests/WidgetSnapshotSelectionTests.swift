// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("What the widget snapshot may hold")
@MainActor
struct WidgetSnapshotSelectionTests {
    private let secret = "ghp_8fK2mQ9xLr4TzW7nB1vC6yH3sJ5dE0aGpU2i"

    private final class Clips {
        let context: ModelContext
        private var clock = Date(timeIntervalSince1970: 1_800_000_000)

        init() throws {
            context = try ModelContext(ModelContainerSetup.makeInMemory())
        }

        @discardableResult
        func add(_ preview: String, type: ClipboardType = .text, pinned: Bool = false) -> ClipboardItem {
            clock += 60
            let item = ClipboardItem(
                type: type, previewText: preview, contentHash: UUID().uuidString, byteSize: preview.utf8.count,
                deviceID: "t", sequenceNumber: 1
            )
            item.timestamp = clock
            item.isPinned = pinned
            context.insert(item)
            return item
        }

        func newest() -> [ClipboardItem] {
            ((try? context.fetch(FetchDescriptor<ClipboardItem>())) ?? []).sorted { $0.timestamp > $1.timestamp }
        }

        func clips(thumbnail: @escaping (ClipboardItem) -> Data? = { _ in nil }) -> [WidgetClip] {
            WidgetSnapshotSelection.clips(from: newest(), reader: .init(source: { _ in "Notes" }, thumbnail: thumbnail))
        }

        func lists(fullText: @escaping (ClipboardItem) -> String?) -> WidgetSnapshotSelection.Lists {
            let all = newest()
            return WidgetSnapshotSelection.lists(
                newest: all, pinned: all.filter(\.isPinned), reader: .init(source: { _ in nil }, fullText: fullText)
            )
        }

        @discardableResult
        func collection(_ name: String, order: Int, rules: PredicateRuleSet? = nil) throws -> Pinboard {
            let board = try Pinboard(
                name: name, symbolName: "folder", colorHex: "#2F8B4C", sortOrder: order, isSmart: rules != nil,
                smartPredicateData: rules.map(SmartCollectionPredicate.encodeRuleSet)
            )
            context.insert(board)
            return board
        }

        @discardableResult
        func add(_ preview: String, type: ClipboardType = .text, in board: Pinboard, order: Int? = nil)
        -> ClipboardItem {
            let item = add(preview, type: type)
            item.collectionID = board.id
            if let order { item.collectionOrder = order }
            return item
        }

        func snapshot(
            locked: Set<UUID> = [],
            fullText: @escaping (ClipboardItem) -> String? = { _ in nil }
        ) throws
            -> WidgetSnapshot
        {
            try WidgetSnapshotSelection.snapshot(
                in: context, now: .now, theme: .brand, reader: .init(source: { _ in nil }, fullText: fullText),
                lockedCollections: locked
            )
        }
    }

    private func texts(_ snapshot: WidgetSnapshot, in board: Pinboard) -> [String] {
        snapshot.clips(inCollection: board.id).map(\.text)
    }

    @Test("a plain collection shows unplaced clips newest first, then hand-placed ones, and only eligible clips")
    func whenAPlainCollectionIsCarried_thenItsOrderAndEligibilityHold() throws {
        let clips = try Clips()
        let work = try clips.collection("Work", order: 0)
        clips.add("older note", in: work)
        clips.add("placed first", in: work, order: 0)
        clips.add("masked", in: work).sensitivityRaw = SensitivityCategory.apiKey.rawValue
        clips.add("expiring", in: work).expiresAt = Date(timeIntervalSince1970: 1_900_000_000)
        clips.add("newer note", in: work)
        clips.add("not in it")

        let snapshot = try clips.snapshot()

        #expect(snapshot.collections == [WidgetCollection(
            id: work.id, name: "Work", symbolName: "folder", colorHex: "#2F8B4C"
        )])
        #expect(texts(snapshot, in: work) == ["newer note", "older note", "placed first"])
        #expect(!snapshot.allClips.contains { $0.text == "masked" || $0.text == "expiring" })
    }

    @Test("a hand-placed clip among a plain collection's newest members keeps its place; one older than them does not")
    func whenACollectionIsLarge_thenItsOrderComesFromItsNewestMembers() throws {
        let clips = try Clips()
        let big = try clips.collection("Big", order: 0)
        clips.add("placed long ago", in: big, order: 0)
        let window = WidgetSnapshotPolicy.collectionScanLimit
        for index in 0..<window - 1 {
            clips.add("member \(index)", in: big, order: index + 2)
        }
        clips.add("placed first, still recent", in: big, order: 1)

        let shown = try texts(clips.snapshot(), in: big)

        #expect(shown.first == "placed first, still recent")
        #expect(shown.dropFirst().first == "member 0")
        #expect(!shown.contains("placed long ago"))
        #expect(shown.count == WidgetSnapshotPolicy.maxClips)
    }

    @Test("the collections carried are the first by sortOrder, as Pesto's lists sort them")
    func whenCollectionsShareASortOrder_thenTheirOrderIsTheStores() throws {
        let clips = try Clips()
        try clips.collection("Zebra", order: 1)
        try clips.collection("Apple", order: 2)
        try clips.collection("Mango", order: 0)

        #expect(try clips.snapshot().collections.map(\.name) == ["Mango", "Zebra", "Apple"])
    }

    @Test("a smart collection shows the newest clips its rules match, and only those that may be shown")
    func whenASmartCollectionIsCarried_thenItsRulesChoose() throws {
        let clips = try Clips()
        let links = try clips.collection("Links", order: 0, rules: PredicateRuleSet(
            combinator: .and,
            groups: [.init(combinator: .and, rules: [PredicateRule(field: .type, op: .equals, value: .string("url"))])]
        ))
        clips.add("https://copypesto.net/a", type: .url)
        clips.add("a note")
        clips.add("https://copypesto.net/secret", type: .url).sensitivityRaw = SensitivityCategory.apiKey.rawValue
        clips.add("https://copypesto.net/b", type: .url)

        let snapshot = try clips.snapshot()

        #expect(snapshot.collection(id: links.id)?.isSmart == true)
        #expect(texts(snapshot, in: links) == ["https://copypesto.net/b", "https://copypesto.net/a"])
    }

    @Test("at most 24 collections in Pesto's order, each with at most eight clips")
    func whenThereAreManyCollections_thenTheCapsHold() throws {
        let clips = try Clips()
        let boards = try (0..<30).reversed().map { try clips.collection("c\($0)", order: $0) }
        let first = try #require(boards.last)
        for index in 0..<12 {
            clips.add("in c0 \(index)", in: first)
        }

        let snapshot = try clips.snapshot()

        #expect(snapshot.collections.map(\.name) == (0..<WidgetSnapshotPolicy.maxCollections).map { "c\($0)" })
        #expect(snapshot.clips(inCollection: first.id).count == WidgetSnapshotPolicy.maxClips)
        let pastTheCap = try #require(boards.first)
        #expect(snapshot.collection(id: pastTheCap.id) == nil)
        #expect(snapshot.clips(from: .collection(pastTheCap.id)).isEmpty)
    }

    @Test("a clip shown in Recent and in collections is carried once; Recent and Pinned keep their own lists")
    func whenAClipIsInSeveralLists_thenItIsCarriedOnce() throws {
        let clips = try Clips()
        let one = try clips.collection("One", order: 0)
        let two = try clips.collection("Two", order: 1, rules: PredicateRuleSet(
            combinator: .and,
            groups: [.init(
                combinator: .and, rules: [PredicateRule(field: .previewText, op: .contains, value: .string("both"))]
            )]
        ))
        let old = clips.add("old, in both", in: one)
        old.timestamp = Date(timeIntervalSince1970: 1)
        for index in 0..<10 {
            clips.add("filler \(index)")
        }
        let shared = clips.add("shared", in: one)

        let snapshot = try clips.snapshot()

        #expect(snapshot.clips.count == WidgetSnapshotPolicy.maxClips)
        #expect(snapshot.clips.first?.id == shared.id)
        #expect(!snapshot.clips.contains { $0.id == old.id })
        #expect(snapshot.collectionClips.map(\.text) == ["old, in both"])
        #expect(Set(snapshot.allClips.map(\.id)).count == snapshot.allClips.count)
        #expect(texts(snapshot, in: one) == ["shared", "old, in both"])
        #expect(texts(snapshot, in: two) == ["old, in both"])
        #expect(snapshot.clip(id: old.id)?.text == "old, in both")
    }

    @Test("a clip only a collection shows gets a whole text only from what Recent and Pinned left")
    func whenTheBudgetIsSpent_thenACollectionClipGetsNoWholeText() throws {
        let chunk = String(repeating: "b", count: WidgetSnapshotPolicy.maxFullTextBytes)
        let full = try Clips()
        let board = try full.collection("Old", order: 0)
        full.add("old one", in: board).timestamp = Date(timeIntervalSince1970: 1)
        for index in 0..<8 {
            full.add("chunk \(index)")
        }
        let spent = try full.snapshot { _ in chunk }
        #expect(spent.collectionClips.map(\.fullText) == [nil])
        #expect(spent.allClips.compactMap(\.fullText).reduce(0) { $0 + $1.utf8.count }
            <= WidgetSnapshotPolicy.maxFullTextTotalBytes)

        let roomy = try Clips()
        let other = try roomy.collection("Old", order: 0)
        roomy.add("old one", in: other).timestamp = Date(timeIntervalSince1970: 1)
        for index in 0..<8 {
            roomy.add("new \(index)")
        }
        #expect(try roomy.snapshot { $0.displayPreviewText }.collectionClips.map(\.fullText) == ["old one"])
    }

    private func capture(_ text: String) -> PasteboardCapture {
        PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: Data(text.utf8), payloadString: text,
            contentHash: SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        )
    }

    @Test("the newest clips that may be shown, newest first, whatever their kind, pinned ones included")
    func whenSelected_thenTheNewestComeFirst() throws {
        let clips = try Clips()
        clips.add("a pinned note", pinned: true)
        clips.add("https://copypesto.net/guide/sync?token=abc", type: .url)
        clips.add("#2F8B4C", type: .color)
        clips.add("let x = 1", type: .code)
        clips.add("photo.heic", type: .image)

        let chosen = clips.clips()

        #expect(chosen.map(\.kind) == [.image, .code, .color, .url, .text])
        #expect(chosen.last?.isPinned == true)
        let link = try #require(chosen.first { $0.kind == .url })
        #expect(link.linkHost == "copypesto.net")
        #expect(link.linkPath == "/guide/sync")
        #expect(chosen.first { $0.kind == .color }?.colorHex == "2F8B4C")
        #expect(chosen.allSatisfy { $0.source == "Notes" })
    }

    @Test("no secret, no clip still being judged, no flagged clip and no expiring clip")
    func whenAClipMustNotLeave_thenItIsNeverSelected() throws {
        let clips = try Clips()
        clips.add("kept")
        clips.add("masked").sensitivityRaw = SensitivityCategory.apiKey.rawValue
        clips.add("being judged").analysisPending = true
        clips.add("picture being judged", type: .image).analysisPending = true
        clips.add("flagged", type: .image).isNSFW = true
        clips.add("expiring").expiresAt = Date(timeIntervalSince1970: 1_900_000_000)

        #expect(clips.clips().map(\.text) == ["kept"])
    }

    @Test("at most eight clips, each text cut to what a widget shows")
    func whenThereIsMore_thenTheBoundsHold() throws {
        let clips = try Clips()
        for index in 0..<20 {
            clips.add("copy \(index) " + String(repeating: "word ", count: 100))
        }
        clips.add("https://" + String(repeating: "l", count: 300) + ".com/path", type: .url)

        let chosen = clips.clips()

        #expect(chosen.count == WidgetSnapshotPolicy.maxClips)
        #expect(chosen[1].text.hasPrefix("copy 19 "))
        #expect(chosen.allSatisfy { $0.text.count <= WidgetSnapshotPolicy.maxPreviewCharacters })
        #expect(chosen[0].linkHost?.count == WidgetSnapshotPolicy.maxLinkPartCharacters)
    }

    @Test("a picture's signals go with it, so the widget places it as the shelf does; other kinds carry none")
    func whenPicture_thenSignalsCarried() throws {
        let clips = try Clips()
        let signals = PictureSignals(kind: .screenCapture, hasTransparency: true)
        clips.add("logo", type: .image).updateMetadata { $0.pictureSignals = signals }
        clips.add("note").updateMetadata { $0.pictureSignals = signals }

        let chosen = clips.clips()

        #expect(chosen.first { $0.kind == .image }?.pictureSignals == signals)
        #expect(chosen.first { $0.kind == .text }?.pictureSignals == nil)
    }

    @Test("a picture's thumbnail is kept only within its own bound and the snapshot's total")
    func whenThumbnailsAreLarge_thenTheBoundsHold() throws {
        let clips = try Clips()
        let oversized = clips.add("too big", type: .image)
        for index in 0..<7 {
            clips.add("picture \(index)", type: .image)
        }
        let big = Data(repeating: 1, count: WidgetSnapshotPolicy.maxThumbnailBytes)

        let chosen = clips.clips { item in
            item.id == oversized.id ? Data(count: WidgetSnapshotPolicy.maxThumbnailBytes + 1) : big
        }

        #expect(chosen.count == 8)
        #expect(chosen.last?.thumbnail == nil, "the oversized thumbnail is dropped, the clip stays")
        let total = chosen.compactMap(\.thumbnail).reduce(0) { $0 + $1.count }
        #expect(total <= WidgetSnapshotPolicy.maxThumbnailTotalBytes)
        #expect(chosen.compactMap(\.thumbnail).count == WidgetSnapshotPolicy.maxThumbnailTotalBytes / big.count)
    }

    @Test("a short text, code, link or color carries its whole text within the bounds; a picture or file never does")
    func whenATextIsShort_thenItsWholeTextIsKept() throws {
        let clips = try Clips()
        let whole = Dictionary(uniqueKeysWithValues: [
            ("long", String(repeating: "a", count: WidgetSnapshotPolicy.maxFullTextBytes + 1)),
            ("short", "the whole note, longer than its preview"), ("pic", "not text"), ("doc", "not text")
        ])
        clips.add("short")
        clips.add("long")
        clips.add("pic", type: .image)
        clips.add("doc", type: .file)

        let chosen = clips.lists { whole[$0.displayPreviewText] }.clips

        #expect(chosen.map(\.fullText) == [nil, nil, nil, "the whole note, longer than its preview"])

        let many = try Clips()
        for index in 0..<8 {
            many.add("chunk \(index)")
        }
        let chunk = String(repeating: "b", count: WidgetSnapshotPolicy.maxFullTextBytes)
        let texts = many.lists { _ in chunk }.clips.compactMap(\.fullText)
        #expect(texts.count == WidgetSnapshotPolicy.maxFullTextTotalBytes / chunk.utf8.count)
    }

    @Test(
        "pinned clips get a list of their own, the newest six that may be shown, sharing what the newest already read"
    )
    func whenPinned_thenTheyHaveTheirOwnList() throws {
        let clips = try Clips()
        for index in 0..<8 {
            clips.add("pin \(index)", pinned: true)
        }
        clips.add("hidden pin", pinned: true).sensitivityRaw = SensitivityCategory.apiKey.rawValue
        for index in 0..<8 {
            clips.add("copy \(index)")
        }
        var reads = 0

        let lists = clips.lists { item in
            reads += 1
            return item.displayPreviewText
        }

        #expect(lists.clips.map(\.text).first == "copy 7")
        #expect(lists.pinned.map(\.text) == ["pin 7", "pin 6", "pin 5", "pin 4", "pin 3", "pin 2"])
        #expect(lists.pinned.allSatisfy { $0.fullText != nil && $0.isPinned })
        #expect(reads == WidgetSnapshotPolicy.maxClips + WidgetSnapshotPolicy.maxPinned)
    }

    @Test("from a real store: a secret found by ingest stays out, the rest is sealed into a file under the bound")
    func whenReadFromAStore_thenSecretsStayOutAndItFits() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())
        try await service.ingest(capture("12 Basil Lane " + String(repeating: "x", count: 5000)))
        try await service.ingest(capture(secret))
        await service.waitForBackgroundWork()

        let snapshot = try WidgetSnapshotSelection.snapshot(
            in: ModelContext(container), now: .now, theme: .brand, lockedCollections: [], source: { _ in nil }
        )

        #expect(snapshot.clips.count == 1)
        #expect(try #require(snapshot.clips.first).text.hasPrefix("12 Basil Lane"))
        #expect(snapshot.clips.first?.fullText == nil, "over the bound, it is copied by opening Pesto")
        #expect(!snapshot.clips.contains { $0.text.contains("ghp_") })
        let sealed = try SealedFileEnvelope.seal(snapshot, as: .widgetSnapshot, with: SymmetricKey(size: .bits256))
        #expect(sealed.count < WidgetSnapshotPolicy.maxFileBytes)
    }

    @Test("the fullest snapshot the bounds allow, every collection full of clips no list shares, still seals")
    func whenEverythingIsAtItsBound_thenItStillSeals() throws {
        let worstText = String(repeating: "\u{1}", count: WidgetSnapshotPolicy.maxPreviewCharacters)
        let worstPart = String(repeating: "\u{1}", count: WidgetSnapshotPolicy.maxLinkPartCharacters)
        let lists = WidgetSnapshotPolicy.maxClips + WidgetSnapshotPolicy.maxPinned
        let count = lists + WidgetSnapshotPolicy.maxCollections * WidgetSnapshotPolicy.maxClips
        let perThumbnail = WidgetSnapshotPolicy.maxThumbnailTotalBytes / count
        let wholeTexts = WidgetSnapshotPolicy.maxFullTextTotalBytes / WidgetSnapshotPolicy.maxFullTextBytes
        let all = (0..<count).map { index in
            WidgetClip(
                id: UUID(), kind: .url, text: worstText,
                fullText: index < wholeTexts ? String(
                    repeating: "\u{1}",
                    count: WidgetSnapshotPolicy.maxFullTextBytes
                ) :
                    nil,
                linkHost: worstPart, linkPath: worstPart, colorHex: "FFFFFF",
                source: String(repeating: "\u{1}", count: WidgetSnapshotPolicy.maxSourceCharacters), date: .now,
                isPinned: true, thumbnail: Data(repeating: 0xFF, count: perThumbnail),
                sourceBundleID: "\(index)." + String(repeating: "a", count: SourceAppLook.maxBundleIDCharacters - 4),
                sourceColorHex: "#FFFFFF"
            )
        }
        let others = Array(all.dropFirst(lists))
        let collections = (0..<WidgetSnapshotPolicy.maxCollections).map { _ in
            WidgetCollection(
                id: UUID(), name: String(repeating: "\u{1}", count: WidgetSnapshotPolicy.maxCollectionNameCharacters),
                symbolName: String(repeating: "\u{1}", count: WidgetSnapshotPolicy.maxSymbolNameCharacters),
                colorHex: "#FFFFFF", isSmart: true
            )
        }
        let members = collections.enumerated().map { index, collection in
            let start = index * WidgetSnapshotPolicy.maxClips
            return (collection.id, others[start..<start + WidgetSnapshotPolicy.maxClips].map(\.id))
        }
        // Every app's icon at its largest, as many as the icons' cap lets in (ADR 0023).
        let largestIcon = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
            + Data(repeating: 0xFF, count: SourceAppIcons.maxIconBytes - 8)
        let snapshot = WidgetSnapshot(
            createdAt: .now, theme: .brand, clips: Array(all.prefix(WidgetSnapshotPolicy.maxClips)),
            pinned: Array(all.prefix(lists).dropFirst(WidgetSnapshotPolicy.maxClips)), collections: collections,
            collectionClipIDs: Dictionary(uniqueKeysWithValues: members), collectionClips: others
        )
        .attachingAppIcons { _ in largestIcon }
        #expect(snapshot.appIcons.count == WidgetSnapshotPolicy.maxAppIconBytes / SourceAppIcons.maxIconBytes)

        let sealed = try SealedFileEnvelope.seal(snapshot, as: .widgetSnapshot, with: SymmetricKey(size: .bits256))
        #expect(sealed.count <= WidgetSnapshotPolicy.maxFileBytes)
    }

    @Test("an image whose OCR preview or sealed file holds a card number is excluded from the widget snapshot")
    func whenImageOCRHasCardNumber_thenExcludedFromWidget() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-widget-ocr-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let key = SymmetricKey(size: .bits256)
        let store = RecognizedTextStore(directory: directory, key: { key })

        let clips = try Clips()
        clips.add("safe note")
        clips.add("Card: 4111 1111 1111 1111", type: .image)
        let deepCardImage = clips.add(String(repeating: "receipt ", count: 60), type: .image)
        try store.save(String(repeating: "receipt ", count: 80) + "\n4111 1111 1111 1111", for: deepCardImage.id)

        let snapshot = try WidgetSnapshotSelection.snapshot(
            in: clips.context, now: .now, theme: .brand, recognizedTexts: store, lockedCollections: [],
            source: { _ in nil }
        )

        #expect(snapshot.clips.map(\.text) == ["safe note"])
    }

    @Test("a pinned clip in a collection is in the Pinned list too, unless the collection is locked")
    func whenPinnedInCollection_thenInThePinnedList() throws {
        let clips = try Clips()
        let board = try clips.collection("Work", order: 0)
        clips.add("standalone pin", pinned: true)
        let collectionClip = clips.add("collection pin", type: .text, in: board)
        collectionClip.isPinned = true

        let snapshot = try clips.snapshot()

        #expect(snapshot.pinned.map(\.text) == ["collection pin", "standalone pin"])
        #expect(snapshot.clips(inCollection: board.id).map(\.text) == ["collection pin"])
        #expect(try clips.snapshot(locked: [board.id]).pinned.map(\.text) == ["standalone pin"])
    }
}

extension WidgetSnapshotSelectionTests {
    @Test("a plain collection is ordered from its newest 60 members: a hand-placed 60th shows, a 61st does not")
    func whenAHandPlacedClipIsPastTheSixtiethMember_thenTheWidgetLeavesItOut() throws {
        let clips = try Clips()
        let inside = try clips.collection("Inside", order: 0)
        clips.add("placed, 60th newest", in: inside, order: 0)
        for index in 0..<59 {
            clips.add("inside \(index)", in: inside, order: index + 1)
        }
        let outside = try clips.collection("Outside", order: 1)
        clips.add("placed, 61st newest", in: outside, order: 0)
        for index in 0..<60 {
            clips.add("outside \(index)", in: outside, order: index + 1)
        }

        let snapshot = try clips.snapshot()

        #expect(texts(snapshot, in: inside).first == "placed, 60th newest")
        #expect(!texts(snapshot, in: outside).contains("placed, 61st newest"))
    }

    @Test("a smart collection still finds a match among the newest 300 clips")
    func whenASmartMatchIsPastTheSixtiethClip_thenTheWidgetStillShowsIt() throws {
        let clips = try Clips()
        let links = try clips.collection("Links", order: 0, rules: PredicateRuleSet(
            combinator: .and,
            groups: [.init(combinator: .and, rules: [PredicateRule(field: .type, op: .equals, value: .string("url"))])]
        ))
        clips.add("https://copypesto.net/old", type: .url)
        for index in 0..<250 {
            clips.add("note \(index)")
        }

        #expect(try texts(clips.snapshot(), in: links) == ["https://copypesto.net/old"])
    }

    @Test("async snapshot decodes uncached picture thumbnails and reuses cached thumbnails on refresh")
    func whenSnapshotAsyncRuns_thenThumbnailsAreDecodedAndCached() async throws {
        let clips = try Clips()
        let sample = try #require(ImageDownsampler.thumbnailPNG(
            from: Data([
                0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x01, 0x00, 0x01, 0x00,
                0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0x21,
                0xF9, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x2C, 0x00, 0x00,
                0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x02, 0x02, 0x44,
                0x01, 0x00, 0x3B
            ]),
            maxPixel: 16
        ))
        let item = clips.add("pic.png", type: .image)
        let sealed = try BlobEncryption().encrypt(sample)
        item.blob = ClipboardBlob(encryptedData: sealed.ciphertext, nonceData: sealed.nonce, mimeType: "public.png")
        try clips.context.save()

        let theme = WidgetSnapshot.Theme(
            lightGround: "FFFFFF", darkGround: "1C211E", lightAccent: "2F8B4C", darkAccent: "2F8B4C"
        )
        let first = try await WidgetSnapshotSelection.snapshotAsync(
            in: clips.context.container, now: .now, theme: theme, lockedCollections: [], source: { _ in "Notes" }
        )
        let firstClip = try #require(first.clips.first)
        let firstThumb = try #require(first.thumbnail(for: firstClip))
        #expect(firstClip.thumbnail == nil, "thumbnails live once on the snapshot, not duplicated on each clip")
        let second = try await WidgetSnapshotSelection.snapshotAsync(
            in: clips.context.container, now: .now, theme: theme, previous: first, lockedCollections: [],
            source: { _ in "Notes" }
        )
        let secondClip = try #require(second.clips.first)
        #expect(second.thumbnail(for: secondClip) == firstThumb)
    }

    @Test("a pinned image clip in both recent and pinned stores its thumbnail once and legacy snapshots still decode")
    func whenImageClipIsRecentAndPinned_thenThumbnailIsStoredOnce() throws {
        let clips = try Clips()
        let item = clips.add("pinned.png", type: .image, pinned: true)
        let thumb = Data(repeating: 0xAB, count: 4096)
        let theme = WidgetSnapshot.Theme(
            lightGround: "FFFFFF", darkGround: "1C211E", lightAccent: "2F8B4C", darkAccent: "2F8B4C"
        )
        let snapshot = try WidgetSnapshotSelection.snapshot(
            in: clips.context, now: .now, theme: theme,
            reader: .init(source: { _ in "Photos" }, thumbnail: { $0.id == item.id ? thumb : nil }),
            lockedCollections: []
        )

        #expect(snapshot.clips.count == 1)
        #expect(snapshot.pinned.count == 1)
        #expect(snapshot.thumbnails.count == 1)
        #expect(snapshot.clips[0].thumbnail == nil)
        #expect(snapshot.pinned[0].thumbnail == nil)
        #expect(snapshot.thumbnail(for: snapshot.clips[0]) == thumb)
        #expect(snapshot.thumbnail(for: snapshot.pinned[0]) == thumb)

        let encoded = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: encoded)
        #expect(decoded.thumbnail(for: decoded.pinned[0]) == thumb)
        // Base64 of one 4 KB thumbnail is ~5.5 KB; two copies would exceed 11 KB.
        #expect(encoded.count < 8500, "thumbnail bytes must not be serialized twice across clips and pinned")

        let legacyClip = snapshot.clips[0].withThumbnail(thumb)
        let legacy = WidgetSnapshot(createdAt: .now, theme: theme, clips: [legacyClip], pinned: [legacyClip])
        let decodedLegacy = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(legacy))
        #expect(decodedLegacy.thumbnail(for: decodedLegacy.clips[0]) == thumb)
        #expect(decodedLegacy.allThumbnails[item.id] == thumb)
    }

    @Test("many pins in a locked collection leave the widget's Pinned list to the others")
    func whenALockedCollectionHoldsManyPins_thenOlderPinsStillShow() throws {
        let clips = try Clips()
        clips.add("open pin", pinned: true)
        let board = UUID()
        for number in 0..<(WidgetSnapshotPolicy.scanLimit + 5) {
            clips.add("locked \(number)", pinned: true).collectionID = board
        }

        #expect(try clips.snapshot(locked: [board]).pinned.map(\.text) == ["open pin"])
    }
}
