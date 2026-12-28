// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
import UIKit
@testable import PestoCore
@testable import PestoMobile

@Suite("iOS LibraryListing stays fast over 5,000 clips")
@MainActor
struct LibraryListingPerformanceTests {
    @Test("listing all and searched views over 5,000 clips completes under 150 ms median")
    func whenListing5000Clips_thenStaysUnderBudget() async throws {
        let library = try await MobileTestLibrary()
        let context = try #require(library.state.historyContainer).mainContext
        let now = Date.now
        for offset in 0..<5000 {
            let item = ClipboardItem(
                type: offset.isMultiple(of: 7) ? .url : .text,
                previewText: "Clip item number \(offset) with searchable keywords",
                contentHash: "hash-\(offset)",
                byteSize: 128,
                deviceID: "test-device",
                sequenceNumber: Int64(offset),
                isPinned: offset.isMultiple(of: 20)
            )
            item.timestamp = now.addingTimeInterval(TimeInterval(-offset))
            context.insert(item)
        }
        try context.save()
        try await library.refreshed()

        let allKey = LibraryListing.Key(
            revision: library.store.revision,
            query: "",
            filter: LibraryFilter(),
            isSearching: false,
            orderVersion: 0,
            textEdits: 0,
            byMeaning: [],
            hidesSensitive: true,
            smartRule: nil
        )
        let searchKey = LibraryListing.Key(
            revision: library.store.revision,
            query: "searchable",
            filter: LibraryFilter(),
            isSearching: true,
            orderVersion: 0,
            textEdits: 0,
            byMeaning: [],
            hidesSensitive: true,
            smartRule: nil
        )

        let clock = ContinuousClock()
        var samples: [Double] = []
        for _ in 0..<5 {
            let order = GridOrder()
            let duration = clock.measure {
                let all = LibraryListing.list(allKey, in: library.store, order: order, smartRule: nil)
                let searched = LibraryListing.list(searchKey, in: library.store, order: order, smartRule: nil)
                #expect(all.ids.count == 5000)
                #expect(searched.ids.count == 5000)
            }
            let ms = Double(duration.components.seconds) * 1000
                + Double(duration.components.attoseconds) / 1_000_000_000_000_000
            samples.append(ms)
        }
        let sorted = samples.sorted()
        let median = sorted[sorted.count / 2]
        #expect(median < 150, "LibraryListing median \(median) ms exceeded 150 ms")
    }

    @Test("iOS and iPadOS cold HistoryStore load, search keystrokes, and QuickInsert write stay fast over 5,000 clips")
    func whenColdBootSearchingAndWritingQuickInsertOver5000Clips_thenStaysWithinBudgets() async throws {
        let library = try await MobileTestLibrary()
        let context = try #require(library.state.historyContainer).mainContext
        let now = Date.now
        let boards = try Self.seed5000ClipsWithBoards(in: context, now: now)

        let clock = ContinuousClock()
        let coldLoadMs = Self.milliseconds(clock.measure { library.store.refresh() })
        #expect(library.store.items.count == 5000)

        let slowestKeystrokeMs = Self.measureSlowestKeystroke(in: library.store)
        let (coldWriteMs, warmWriteMs) = try Self.measureQuickInsertWrite(in: context, boards: boards, now: now)

        Self.emitMetric(
            "mobile 5,000 clips: cold load \(coldLoadMs) ms, slowest keystroke \(slowestKeystrokeMs) ms, "
                + "QuickInsert write cold \(coldWriteMs) ms / warm \(warmWriteMs) ms"
        )
        if !Self.isCI {
            #expect(coldLoadMs < 350, "cold 5,000-clip HistoryStore load \(coldLoadMs) ms exceeded 350 ms")
            #expect(slowestKeystrokeMs < 50, "slowest search keystroke \(slowestKeystrokeMs) ms exceeded 50 ms")
            #expect(coldWriteMs < 250, "cold QuickInsert write \(coldWriteMs) ms exceeded 250 ms")
            #expect(warmWriteMs < 150, "warm QuickInsert write \(warmWriteMs) ms exceeded 150 ms")
        }
    }

    private static func seed5000ClipsWithBoards(in context: ModelContext, now: Date) throws -> [Pinboard] {
        let boards: [Pinboard] = (0..<12).map { index in
            Pinboard(name: "Board \(index)", symbolName: "folder", colorHex: "#2F8B4C", sortOrder: index)
        }
        for board in boards {
            context.insert(board)
        }
        for offset in 0..<5000 {
            let item = ClipboardItem(
                type: offset.isMultiple(of: 7) ? .url : .text,
                previewText: "Clip item number \(offset) with searchable keywords",
                contentHash: "cold-hash-\(offset)",
                byteSize: 128,
                deviceID: "test-device",
                sequenceNumber: Int64(offset),
                isPinned: offset.isMultiple(of: 20)
            )
            item.timestamp = now.addingTimeInterval(TimeInterval(-offset))
            if offset < 600 { item.collectionID = boards[offset % boards.count].id }
            context.insert(item)
        }
        try context.save()
        return boards
    }

    private static func measureSlowestKeystroke(in store: HistoryStore) -> Double {
        let order = GridOrder()
        var slowest = 0.0
        for query in ["c", "cl", "cli", "clip", "clip item number 4", "clip item number 49", "searchable"] {
            let key = LibraryListing.Key(
                revision: store.revision, query: query, filter: LibraryFilter(), isSearching: true,
                orderVersion: 0, textEdits: 0, byMeaning: [], hidesSensitive: true, smartRule: nil
            )
            let ms = medianMs(runs: 3) {
                #expect(!LibraryListing.list(key, in: store, order: order, smartRule: nil).ids.isEmpty)
            }
            slowest = max(slowest, ms)
        }
        return slowest
    }

    private static func measureQuickInsertWrite(
        in context: ModelContext, boards: [Pinboard], now: Date
    ) throws
    -> (coldMs: Double, warmMs: Double) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mobile-qi-write-perf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let key = SymmetricKey(size: .bits256)
        let quickFile = QuickInsertFile(root: root)
        let options = QuickInsertSelection.Options(
            collectionIDs: boards.map(\.id), keyboardEnabled: true, autoFillEnabled: true
        )
        let cache = QuickInsertSelection.CleanTextCache()
        let clock = ContinuousClock()
        let coldMs = try milliseconds(clock.measure {
            let set = try QuickInsertSelection.set(
                in: context, now: now, options: options, text: { $0.previewText }, cleanTextCache: cache
            )
            #expect(!set.entries.isEmpty)
            try quickFile.write(set, with: key)
        })
        let warmMs = try medianMs(runs: 3) {
            let set = try QuickInsertSelection.set(
                in: context, now: now, options: options, text: { $0.previewText }, cleanTextCache: cache
            )
            try quickFile.write(set, with: key)
        }
        return (coldMs, warmMs)
    }

    @Test("PestoKeyboard and PestoAutoFill open sealed quick-insert sets and predecode thumbnails fast")
    func whenKeyboardAndAutoFillOpenSealedSet_thenLatencyStaysWithinBudgets() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mobile-ext-perf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let key = SymmetricKey(size: .bits256)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let png = Self.makeSolidPNG(size: CGSize(width: 240, height: 180))
        let entries: [QuickInsertEntry] = (0..<240).map { idx in
            let isImage = idx < 6
            return QuickInsertEntry(
                id: UUID(),
                section: idx < 20 ? .pinned : .recent,
                kind: isImage ? .image : .text,
                title: isImage ? "Photo \(idx)" : "Clip \(idx)",
                text: isImage ? "" : "Body text for clip \(idx) copied on Mac",
                expandsOnInsert: false,
                date: now.addingTimeInterval(Double(-idx * 30)),
                thumbnail: isImage ? png : nil
            )
        }
        let set = QuickInsertSet(createdAt: now, entries: entries, accent: .brand, keyboardSize: .system)
        let quickFile = QuickInsertFile(root: root)
        try quickFile.write(set, with: key)

        let thumbnails = KeyboardThumbnails()
        let keyboardOpenMs = try Self.medianMs {
            let loaded = try quickFile.read(with: key)
            let menu = KeyboardMenu(hasFullAccess: true, now: now) { loaded }
            let predecoded = KeyboardThumbnails.predecodePictures(for: menu.entries(for: .all), key: key)
            #expect(predecoded.count == 6)
            thumbnails.removeAll()
            let generation = thumbnails.currentGeneration
            thumbnails.installPredecoded(predecoded, expectedGeneration: generation)
            #expect(thumbnails.cachedPicture(for: entries[0].id) != nil)
            thumbnails.removeAll()
        }
        let autoFillOpenMs = try Self.medianMs {
            let loaded = try quickFile.read(with: key)
            let menu = QuickInsertMenu(set: loaded, now: now)
            #expect(!menu.groups(matching: "", chip: .all).isEmpty)
        }

        Self.emitMetric(
            "mobile extensions: keyboard open + 6 thumbs \(keyboardOpenMs) ms, autofill open \(autoFillOpenMs) ms"
        )
        if !Self.isCI {
            #expect(keyboardOpenMs < 120, "Keyboard open + 6-thumb predecode \(keyboardOpenMs) ms exceeded 120 ms")
            #expect(autoFillOpenMs < 40, "AutoFill open \(autoFillOpenMs) ms exceeded 40 ms")
        }
    }

    @Test("PestoWidget snapshot decode and PestoShare collections + HPKE inbox seal stay fast")
    func whenWidgetAndShareExtensionsOpenAndSeal_thenLatencyStaysWithinBudgets() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mobile-ext-perf-ws-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let key = SymmetricKey(size: .bits256)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let widgetSnapshot = WidgetSnapshot(
            createdAt: now,
            theme: .brand,
            clips: (0..<8).map {
                WidgetClip(
                    id: UUID(), kind: .text, text: "Widget clip \($0)", source: "Notes",
                    date: now.addingTimeInterval(Double(-$0 * 60)), isPinned: false
                )
            }
        )
        let widgetFile = SealedGroupFile(root: root, format: .widgetSnapshot)
        try widgetFile.write(widgetSnapshot, with: key)
        let widgetOpenMs = try Self.medianMs {
            let decoded = try widgetFile.read(WidgetSnapshot.self, with: key)
            #expect(decoded.clips.count == 8)
        }

        let shareSnapshot = ShareCollectionsSnapshot(
            entries: (0..<12).map {
                ShareCollectionsSnapshot.Entry(id: UUID(), name: "Col \($0)", symbolName: "folder", colorHex: "#2F8B4C")
            }
        )
        let shareFile = SealedGroupFile(root: root, format: .shareCollections)
        try shareFile.write(shareSnapshot, with: key)
        let inbox = SharedInbox(root: root)
        let inboxKeys = InboxKeyStore(secrets: MemorySecrets())
        try inbox.publish(InboxPublicKey(inboxKeys.loadOrCreatePair()))
        let shareAndSealMs = try Self.medianMs {
            let cols = try shareFile.read(ShareCollectionsSnapshot.self, with: key)
            #expect(cols.entries.count == 12)
            let item = try #require(InboxItem.text("Shared article link https://copypesto.net"))
            try inbox.deposit(item)
        }

        Self.emitMetric(
            "mobile widget/share: widget decode \(widgetOpenMs) ms, share decode + HPKE seal \(shareAndSealMs) ms"
        )
        if !Self.isCI {
            #expect(widgetOpenMs < 20, "Widget snapshot decode \(widgetOpenMs) ms exceeded 20 ms")
            #expect(shareAndSealMs < 40, "Share decode + HPKE seal \(shareAndSealMs) ms exceeded 40 ms")
        }
    }

    fileprivate static var isCI: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["PESTO_CI"] != nil || env["CI"] != nil
    }

    fileprivate static func emitMetric(_ message: String) {
        fputs("[PERF] \(message)\n", stderr)
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1000.0
            + Double(duration.components.attoseconds) / 1_000_000_000_000_000.0
    }

    private static func medianMs(runs: Int = 5, _ block: () throws -> Void) rethrows -> Double {
        let clock = ContinuousClock()
        var samples: [Double] = []
        samples.reserveCapacity(runs)
        for _ in 0..<runs {
            let duration = try clock.measure { try block() }
            samples.append(milliseconds(duration))
        }
        samples.sort()
        return samples[samples.count / 2]
    }

    private static func makeSolidPNG(size: CGSize) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.systemGreen.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
        return image.pngData() ?? Data()
    }
}

extension MobilePasteboardGlobals {
    @Suite("iOS and iPadOS copyAsync stays fast")
    @MainActor
    struct MobileCopyPerformanceTests {
        @Test("iOS and iPadOS copyAsync stays fast for text and 64 KB clips")
        func whenCopyingClipsViaCopyAsync_thenLatencyStaysUnderBudget() async throws {
            let library = try await MobileTestLibrary()
            let small = try await library.add("Quick reply clip")
            let longText = String(repeating: "Long document line. ", count: 3400)
            try await library.service.ingest(#require(ClipCapture.text(longText)))
            let large = try await library.settle()
            #expect(large.byteSize > 32_768)

            let clock = ContinuousClock()
            var samples: [Double] = []
            for _ in 0..<5 {
                let duration = await clock.measure {
                    #expect(await library.state.copyAsync(small))
                    #expect(await library.state.copyAsync(large))
                }
                let ms = Double(duration.components.seconds) * 1000.0
                    + Double(duration.components.attoseconds) / 1_000_000_000_000_000.0
                samples.append(ms)
            }
            let median = samples.sorted()[samples.count / 2]
            LibraryListingPerformanceTests.emitMetric("mobile copyAsync (small + 64 KB): \(median) ms")
            if !LibraryListingPerformanceTests.isCI {
                #expect(median < 150, "copyAsync small+64KB median \(median) ms exceeded 150 ms")
            }
        }
    }
}
