// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("PR 2 Core indexing, QuickInsert, SealedFile v2, and memory caps")
@MainActor
struct Wave1CorePerfRemediationTests {
    // MARK: - P0-4: Row-level Smart Predicate Parity & Lock Hygiene

    @Test("HistoryIndex rowMatcher matches PredicateRuleSet bit-for-bit across Code, Links, Marked, Snippets, Tags")
    func whenSmartCollectionUsesRowMatcher_thenResultsMatchPredicateRuleSetExactly() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        let link = ClipboardItem(
            timestamp: now, type: .url, sourceBundleID: "com.apple.Safari",
            previewText: "https://copypesto.net/guide", contentHash: "h1",
            byteSize: 27, deviceID: "mac", sequenceNumber: 1
        )
        let code = ClipboardItem(
            timestamp: now.addingTimeInterval(-10), type: .code, sourceBundleID: "com.apple.dt.Xcode",
            previewText: "func hello() -> Int { return 1 }", contentHash: "h2",
            byteSize: 32, deviceID: "mac", sequenceNumber: 2
        )
        code.detectedLanguage = "swift"
        let curl = ClipboardItem(
            timestamp: now.addingTimeInterval(-20), type: .code, sourceBundleID: "com.apple.Terminal",
            previewText: "$ curl -s https://example.com", contentHash: "h3",
            byteSize: 29, deviceID: "mac", sequenceNumber: 3
        )
        curl.detectedLanguage = "shell"
        let snippet = ClipboardItem(
            timestamp: now.addingTimeInterval(-30), type: .text, sourceBundleID: "com.apple.Notes",
            previewText: "Hi {{input:Name}}, welcome!", contentHash: "h4",
            byteSize: 27, deviceID: "mac", sequenceNumber: 4
        )
        snippet.isPinned = true
        let marked = ClipboardItem(
            timestamp: now.addingTimeInterval(-40), type: .text, sourceBundleID: "com.apple.Notes",
            previewText: "Important release note", contentHash: "h5",
            byteSize: 22, deviceID: "mac", sequenceNumber: 5
        )
        marked.mark = .yellow
        marked.tags = ["release"]
        let gif = ClipboardItem(
            timestamp: now.addingTimeInterval(-50), type: .image, sourceBundleID: "com.apple.Safari",
            previewText: "", contentHash: "h6", byteSize: 100, deviceID: "mac", sequenceNumber: 6
        )
        gif.updateMetadata { $0.isAnimated = true }
        let still = ClipboardItem(
            timestamp: now.addingTimeInterval(-60), type: .image, sourceBundleID: "com.apple.Safari",
            previewText: "", contentHash: "h7", byteSize: 100, deviceID: "mac", sequenceNumber: 7
        )
        still.updateMetadata { $0.isAnimated = false }

        let all = [link, code, curl, snippet, marked, gif, still]
        for item in all {
            context.insert(item)
        }
        try context.save()

        let index = HistoryIndex(items: all)
        let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

        for (label, ruleSet) in Self.smartParityRuleSets() {
            #expect(index.rowMatcher(for: ruleSet) != nil, "\(label) should use rowMatcher")
            let fastIDs = index.matching(HistoryCriteria(), smartRuleSet: ruleSet)
            let expectedIDs = index.matching(HistoryCriteria()) { id in
                guard let item = byID[id] else { return false }
                return ruleSet.matches(item)
            }
            #expect(fastIDs == expectedIDs, "Mismatch for \(label)")
        }
    }

    private static func smartParityRuleSets() -> [(String, PredicateRuleSet)] {
        func single(_ field: PredicateRule.Field, _ op: PredicateRule.Operator, _ val: PredicateRule.Value)
            -> PredicateRuleSet
        {
            PredicateRuleSet(combinator: .and, groups: [.init(combinator: .and, rules: [
                PredicateRule(field: field, op: op, value: val)
            ])])
        }
        return [
            ("Snippets", PredicateRuleSet.snippets),
            ("Links", single(.contentShape, .equals, .string("link"))),
            ("Code", single(.contentShape, .equals, .string("code"))),
            ("cURL", single(.contentShape, .equals, .string("curl"))),
            ("GIF", single(.contentShape, .equals, .string("gif"))),
            ("Marked", single(.isMarked, .isTrue, .none)),
            ("ExplicitSnippetsTag", single(.tags, .equals, .string("snippets"))),
            ("ReleaseTag", single(.tags, .equals, .string("release")))
        ]
    }

    @Test("dropSearchText clears preview-derived flags and disables preview-dependent rowMatcher on History Lock")
    func whenHistoryIndexDropsSearchText_thenPreviewDerivedRowMatcherIsDisabled() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let snippet = ClipboardItem(
            type: .text, previewText: "Hi {{input:Name}}", contentHash: "lock-h1",
            byteSize: 17, deviceID: "mac", sequenceNumber: 1
        )
        snippet.isPinned = true
        context.insert(snippet)
        try context.save()

        var index = HistoryIndex(items: [snippet])
        #expect(index.rowMatcher(for: PredicateRuleSet.snippets) != nil)

        index.dropSearchText()
        #expect(!index.hasSearchText)
        #expect(index.rowMatcher(for: PredicateRuleSet.snippets) == nil)
        let curlRules = PredicateRuleSet(
            combinator: .and,
            groups: [.init(combinator: .and, rules: [
                PredicateRule(field: .contentShape, op: .equals, value: .string("curl"))
            ])]
        )
        #expect(index.rowMatcher(for: curlRules) == nil)
    }

    // MARK: - P1-4: SealedFileEnvelope v2 Binary Plist + v1 JSON Legacy Read & Downgrade Rejection

    @Test("SealedFileEnvelope v2 round-trips all four formats and opens legacy v1 JSON files, rejecting downgrades")
    func whenSealingV2AndReadingV1_thenRoundTripAndDowngradeProtectionHold() throws {
        let key = SymmetricKey(size: .bits256)
        let clipID = UUID()
        let boardID = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        let snapshot = WidgetSnapshot(
            createdAt: now,
            theme: .brand,
            clips: [WidgetClip(id: clipID, kind: .text, text: "Hello", source: "Notes", date: now)],
            pinned: [],
            collections: [WidgetCollection(id: boardID, name: "Work", symbolName: "folder", colorHex: "#2F8B4C")],
            collectionClipIDs: [boardID: [clipID]],
            collectionClips: [],
            appIcons: ["com.apple.Notes": Data([0x89, 0x50, 0x4E, 0x47])],
            thumbnails: [clipID: Data([0xFF, 0xD8, 0xFF])]
        )

        let sealedV2 = try SealedFileEnvelope.seal(snapshot, as: .widgetSnapshot, with: key)
        #expect(sealedV2[8] == 2)
        let openedV2 = try SealedFileEnvelope.open(WidgetSnapshot.self, from: sealedV2, as: .widgetSnapshot, with: key)
        #expect(openedV2 == snapshot)

        // Legacy v1 JSON written before upgrade opens seamlessly under v2 format.
        let legacyWidgetFormat = SealedFileFormat(
            fileName: AppIdentity.widgetSnapshotFileName, magic: "PESTOWGT", version: 1,
            purpose: "pesto.widget-snapshot.v1", maxFileBytes: WidgetSnapshotPolicy.maxFileBytes
        )
        let sealedV1 = try SealedFileEnvelope.seal(snapshot, as: legacyWidgetFormat, with: key)
        #expect(sealedV1[8] == 1)
        let openedV1 = try SealedFileEnvelope.open(WidgetSnapshot.self, from: sealedV1, as: .widgetSnapshot, with: key)
        #expect(openedV1 == snapshot)

        // Flipping version byte 2 -> 1 on a v2 envelope must fail AAD authentication.
        var downgraded = Data(sealedV2)
        downgraded[8] = 1
        #expect(throws: SealedFileError.wrongKey) {
            try SealedFileEnvelope.open(WidgetSnapshot.self, from: downgraded, as: .widgetSnapshot, with: key)
        }

        // Verify remaining formats round-trip under v2 binary plist.
        let additions = KeyboardAdditions(items: [
            KeyboardAddition(
                entry: QuickInsertEntry(
                    id: clipID, section: .recent, kind: .text, title: "Quick note", text: "Quick note",
                    expandsOnInsert: false, date: now
                ),
                inboxFile: "clip-1.pestoinbox"
            )
        ])
        let sealedKBA = try SealedFileEnvelope.seal(additions, as: .keyboardAdditions, with: key)
        #expect(sealedKBA[8] == 2)
        #expect(
            try SealedFileEnvelope.open(KeyboardAdditions.self, from: sealedKBA, as: .keyboardAdditions, with: key)
                == additions
        )

        let shareCols = ShareCollectionsSnapshot(entries: [
            ShareCollectionsSnapshot.Entry(id: boardID, name: "Work", symbolName: "folder", colorHex: "#2F8B4C")
        ])
        let sealedShare = try SealedFileEnvelope.seal(shareCols, as: .shareCollections, with: key)
        #expect(sealedShare[8] == 2)
        #expect(
            try SealedFileEnvelope.open(
                ShareCollectionsSnapshot.self, from: sealedShare, as: .shareCollections, with: key
            ) == shareCols
        )
    }

    @Test("SealedFileEnvelope v2 maps corrupt bplist and empty plaintext under valid key/AAD to .damaged")
    func whenV2EnvelopeHasCorruptOrEmptyPayload_thenMapsToDamaged() throws {
        let key = SymmetricKey(size: .bits256)
        let header = Data("PESTOWGT".utf8) + Data([2])
        let aad = header + Data("pesto.widget-snapshot.v2".utf8)
        let badPayload = try AES.GCM.seal(Data("not-a-bplist".utf8), using: key, authenticating: aad)
        var corruptV2 = header
        corruptV2.append(badPayload.combined ?? Data())
        #expect(throws: SealedFileError.damaged) {
            try SealedFileEnvelope.open(WidgetSnapshot.self, from: corruptV2, as: .widgetSnapshot, with: key)
        }
        let emptyPayload = try AES.GCM.seal(Data(), using: key, authenticating: aad)
        var emptyV2 = header
        emptyV2.append(emptyPayload.combined ?? Data())
        #expect(throws: SealedFileError.damaged) {
            try SealedFileEnvelope.open(WidgetSnapshot.self, from: emptyV2, as: .widgetSnapshot, with: key)
        }
    }

    // MARK: - P0-7: QuickInsertCleanTextCache Negative Verdicts & Pre-Decrypt Budget Guard

    @Test("QuickInsertCleanTextCache caches rejected secret verdicts so pass 2 never decrypts them again")
    func whenSecretClipRejectedInQuickInsert_thenSecondRebuildSkipsReaderText() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let cleanItem = ClipboardItem(
            type: .text, previewText: "Hello", contentHash: "clean-1", byteSize: 5, deviceID: "m", sequenceNumber: 1
        )
        let secretItem = ClipboardItem(
            type: .text, previewText: "token", contentHash: "secret-1", byteSize: 40, deviceID: "m", sequenceNumber: 2
        )
        context.insert(cleanItem)
        context.insert(secretItem)
        try context.save()

        let cache = QuickInsertCleanTextCache()
        var reads: [UUID: Int] = [:]
        let reader = QuickInsertSelection.Reader(text: { item in
            reads[item.id, default: 0] += 1
            if item.id == secretItem.id {
                return "ghp_1234567890abcdef1234567890abcdef1234"
            }
            return "Hello"
        })

        let first = QuickInsertSelection.lists(
            pinned: [], recent: [cleanItem, secretItem], collections: [], reader: reader, cleanTextCache: cache
        )
        #expect(first.entries.map(\.id) == [cleanItem.id])
        #expect(reads[cleanItem.id] == 1)
        #expect(reads[secretItem.id] == 1)

        let second = QuickInsertSelection.lists(
            pinned: [], recent: [cleanItem, secretItem], collections: [], reader: reader, cleanTextCache: cache
        )
        #expect(second.entries.map(\.id) == [cleanItem.id])
        #expect(reads[cleanItem.id] == 1)
        #expect(reads[secretItem.id] == 1)

        cache.removeAll()
        #expect(cache.isEmpty)
    }

    @Test("QuickInsertSelection skips decrypting clips whose byteSize exceeds remaining text budget")
    func whenClipExceedsRemainingBudget_thenReaderTextIsNotCalled() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let fillers = (0..<32).map { idx -> ClipboardItem in
            let item = ClipboardItem(
                type: .text, previewText: "big \(idx)", contentHash: "fill-\(idx)",
                byteSize: 32_768, deviceID: "m", sequenceNumber: Int64(idx + 1)
            )
            context.insert(item)
            return item
        }
        let oversizedForRemaining = ClipboardItem(
            type: .text, previewText: "tail", contentHash: "tail-1",
            byteSize: 16_384, deviceID: "m", sequenceNumber: 99
        )
        context.insert(oversizedForRemaining)
        try context.save()

        let fillerBody = String(repeating: "a", count: 32_768)
        var tailReadCount = 0
        let reader = QuickInsertSelection.Reader(text: { item in
            if item.id == oversizedForRemaining.id {
                tailReadCount += 1
                return String(repeating: "b", count: 16_384)
            }
            return fillerBody
        })

        let result = QuickInsertSelection.lists(
            pinned: [], recent: fillers + [oversizedForRemaining], collections: [], reader: reader
        )
        #expect(result.entries.count == 32)
        #expect(tailReadCount == 0)
    }

    // MARK: - P0-6: PreviewTextCache Metadata Cap & Uncached Metadata

    @Test("PreviewTextCache bounds metadata cache to metadataCapacity and uncachedMetadata does not pollute cache")
    func whenMetadataExceedsCapacity_thenCacheIsCappedAndUncachedReadSkipsInsert() throws {
        let cache = PreviewTextCache(capacity: 64, metadataCapacity: 32)
        for idx in 0..<50 {
            _ = cache.metadata(id: UUID(), nonce: Data([UInt8(idx)])) {
                ItemMetadata(customTitle: "Clip \(idx)")
            }
        }
        #expect(cache.metadataCount <= 32)

        PreviewTextCache.shared.clear()
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let item = ClipboardItem(
            type: .text, previewText: "Hello", contentHash: "uncached-1",
            byteSize: 5, deviceID: "m", sequenceNumber: 1
        )
        context.insert(item)
        item.updateMetadata { $0.customTitle = "Stamped" }
        try context.save()

        PreviewTextCache.shared.clear()
        #expect(PreviewTextCache.shared.metadataCount == 0)
        #expect(item.uncachedMetadata.customTitle == "Stamped")
        #expect(PreviewTextCache.shared.metadataCount == 0)
    }

    // MARK: - P0-1/P0-4: StorageService Stamps metadata.isAnimated for Images

    @Test("StorageService stamps metadata.isAnimated true for GIFs and false for static PNGs")
    func whenIngestingImages_thenIsAnimatedMetadataIsStamped() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let storage = StorageService(modelContainer: container, environment: .testing())

        let gifData = SeedFixtures.animatedGIFData(side: 16)
        try await storage.ingest(PasteboardCapture(
            typeIdentifier: "com.compuserve.gif", payload: gifData,
            frontmostBundleID: "com.apple.Safari", contentHash: gifData.sha256Hex
        ))
        let pngData = MixedSeed.pngData(seed: 1, width: 16, height: 16)
        try await storage.ingest(PasteboardCapture(
            typeIdentifier: "public.png", payload: pngData,
            frontmostBundleID: "com.apple.Safari", contentHash: pngData.sha256Hex
        ))

        let context = ModelContext(container)
        let items = try context.fetch(FetchDescriptor<ClipboardItem>(
            sortBy: [SortDescriptor(\.sequenceNumber, order: .forward)]
        ))
        #expect(items.count == 2)
        #expect(items[0].metadata.isAnimated == true)
        #expect(items[1].metadata.isAnimated == false)
    }

    // MARK: - Security Audit Regression Tests

    @Test("Indented # comment in YAML/config does not suppress secret detection as a Markdown heading")
    func whenConfigHasIndentedHashCommentAndPassword_thenSecretIsStillDetected() {
        let yamlConfig = """
        database:
          # Production database configuration for the primary cluster in eu-central-1
          host: db.internal.example.com
          port: 5432
          user: app_service_writer
          password: SuperSecretPassword99!
        """
        #expect(SensitiveContentDetector.detect(in: yamlConfig) != nil)
    }

    @Test("QuickInsertCleanTextCache rejects stale generation writes after removeAll (History Lock race)")
    func whenRemoveAllRunsMidRebuild_thenStaleGenerationStoreIsNoOp() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let item = ClipboardItem(
            type: .text, previewText: "Plain", contentHash: "race-1",
            byteSize: 5, deviceID: "m", sequenceNumber: 1
        )
        context.insert(item)
        try context.save()

        let cache = QuickInsertCleanTextCache()
        let beforeLockGen = cache.currentGeneration
        cache.removeAll()
        cache.store("Plain", for: item, expectedGeneration: beforeLockGen)
        cache.storePrewarmed(
            .clean("Plain"), id: item.id, contentHash: item.contentHash,
            byteSize: item.byteSize, textLength: item.textLength, expectedGeneration: beforeLockGen
        )
        #expect(cache.isEmpty)
        #expect(cache.textVerdict(for: item) == nil)
    }

    @Test("HistoryRow with includingText: false does not populate PreviewTextCache even for pinned clips while locked")
    func whenLockedHistoryRowBuilt_thenPreviewTextCacheStaysEmpty() throws {
        PreviewTextCache.shared.clear()
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let item = ClipboardItem(
            type: .code, previewText: "", contentHash: "locked-row-1",
            byteSize: 20, deviceID: "m", sequenceNumber: 1
        )
        item.isPinned = true
        item.detectedLanguage = "shell"
        let sealed = try BlobEncryption().encrypt(
            Data("echo {{input:Name}}".utf8),
            associatedData: BlobEncryption.associatedData(itemID: item.id, field: .preview)
        )
        item.previewCiphertext = sealed.ciphertext
        item.previewNonce = sealed.nonce
        item.previewAADBound = true
        context.insert(item)
        item.updateMetadata { $0.customTitle = "Locked Title" }
        try context.save()

        PreviewTextCache.shared.clear()
        _ = HistoryRow(item, includingText: false)
        #expect(PreviewTextCache.shared.metadataCount == 0)
        #expect(PreviewTextCache.shared.count < 1)

        var index = HistoryIndex(items: [item])
        #expect(index.rows.first?.contentShapeCode == HistoryRow.ContentShapeCode.code.rawValue)
        index.dropSearchText()
        #expect(index.rows.first?.contentShapeCode == HistoryRow.ContentShapeCode.unknown.rawValue)
    }
}

extension Wave1CorePerfRemediationTests {
    @Test("SealedFileEnvelope falls back to v1 UTF-8 JSON when non-ASCII UTF-16BE bplist doubling exceeds maxFileBytes")
    func whenNonASCIIQuickInsertDoublesPastMaxBytesInBplist_thenSealsAsV1JSONAndRoundTrips() throws {
        let key = SymmetricKey(size: .bits256)
        // Each 32 KB entry has one smart quote so bplist00 encodes the whole string in UTF-16BE (~64 KB each).
        // 60 entries * 32 KB = ~1.9 MB UTF-8 JSON (fits under 3 MB), but ~3.8 MB in bplist00 (> 3 MB).
        let basePadding = String(repeating: "a", count: 31_000)
        let entries = (0..<60).map { idx in
            QuickInsertEntry(
                id: UUID(), section: .recent, kind: .text, title: "Entry \(idx)", text: "\u{2019}\(idx)-\(basePadding)",
                expandsOnInsert: false, date: Date(timeIntervalSince1970: 1_800_000_000)
            )
        }
        let set = QuickInsertSet(createdAt: Date(timeIntervalSince1970: 1_800_000_000), entries: entries)
        let sealed = try SealedFileEnvelope.seal(set, as: .quickInsert, with: key)
        #expect(sealed.count <= QuickInsertPolicy.maxFileBytes)
        #expect(sealed[8] == 1)
        let opened = try SealedFileEnvelope.open(QuickInsertSet.self, from: sealed, as: .quickInsert, with: key)
        #expect(opened == set)
    }

    @Test("WidgetSnapshotSelection prioritizes newly copied images over older cached thumbnails when budget is full")
    func whenNewImageArrivesWithFullPreviousThumbnailBudget_thenNewImageWinsThumbnailSlot() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let png = MixedSeed.pngData(seed: 7, width: 64, height: 64)

        var oldItems: [ClipboardItem] = []
        var previousThumbs: [UUID: Data] = [:]
        // Fill previous snapshot's thumbnail budget (160 KB) with 7 older cached thumbnails (~23 KB each).
        for idx in 0..<7 {
            let item = ClipboardItem(
                timestamp: now.addingTimeInterval(Double(-100 - idx)), type: .image,
                previewText: "", contentHash: "old-\(idx)", byteSize: png.count,
                deviceID: "m", sequenceNumber: Int64(idx + 1)
            )
            let env = try BlobEncryption().encrypt(
                png, associatedData: BlobEncryption.associatedData(itemID: item.id, field: .blob)
            )
            let blob = ClipboardBlob(encryptedData: env.ciphertext, nonceData: env.nonce, mimeType: "public.png")
            blob.aadBound = true
            item.blob = blob
            context.insert(item)
            context.insert(blob)
            oldItems.append(item)
            previousThumbs[item.id] = Data(repeating: 0xAB, count: 23_000)
        }
        let newestItem = ClipboardItem(
            timestamp: now, type: .image, previewText: "", contentHash: "newest-img",
            byteSize: png.count, deviceID: "m", sequenceNumber: 99
        )
        let newestEnv = try BlobEncryption().encrypt(
            png, associatedData: BlobEncryption.associatedData(itemID: newestItem.id, field: .blob)
        )
        let newestBlob = ClipboardBlob(
            encryptedData: newestEnv.ciphertext, nonceData: newestEnv.nonce, mimeType: "public.png"
        )
        newestBlob.aadBound = true
        newestItem.blob = newestBlob
        context.insert(newestItem)
        context.insert(newestBlob)
        try context.save()

        let previous = WidgetSnapshot(
            createdAt: now.addingTimeInterval(-60),
            theme: .brand,
            clips: oldItems.map { WidgetClip(id: $0.id, kind: .image, text: "", source: nil, date: $0.timestamp) },
            thumbnails: previousThumbs
        )
        let updated = try WidgetSnapshotSelection.snapshot(
            in: context, now: now, theme: .brand, previous: previous, lockedCollections: [], source: { _ in nil }
        )
        #expect(updated.thumbnails[newestItem.id] != nil)
        let totalBytes = updated.thumbnails.values.reduce(0) { $0 + $1.count }
        #expect(totalBytes <= WidgetSnapshotPolicy.maxThumbnailTotalBytes)
    }
}
