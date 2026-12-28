// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import PestoCore
import SwiftData
import XCTest
@testable import Pesto

/// Budget: filtering a 5,000-item history while typing must stay under 16 ms per keystroke (one frame).
final class LargeHistoryPerformanceTests: XCTestCase {
    private func makeContext(count: Int) throws -> ModelContext {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let encryption = BlobEncryption()
        for index in 0..<count {
            let text = "Clip number \(index): the quick brown fox jumps over the lazy dog, again and again."
            let item = ClipboardItem(
                type: .text,
                previewText: "",
                contentHash: "hash-\(index)",
                byteSize: text.utf8.count,
                deviceID: "perf",
                sequenceNumber: Int64(index)
            )
            let aad = BlobEncryption.associatedData(itemID: item.id, field: .preview)
            let envelope = try encryption.encrypt(Data(text.utf8), associatedData: aad)
            item.previewCiphertext = envelope.ciphertext
            item.previewNonce = envelope.nonce
            item.previewAADBound = true
            context.insert(item)
        }
        try context.save()
        return context
    }

    /// The shelf filters rows on the history index (`HistoryIndex`), not the clips: a keystroke reads no SwiftData
    /// property. Before the index the same keystroke took 79 ms over 5,000 clips (19 ms for the preview alone).
    @MainActor
    func test_searchKeystroke_over5000Items_underAQuarterOfAFrame() throws {
        let context = try makeContext(count: 5000)
        let items = try context.fetch(FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(
            \.timestamp,
            order: .reverse
        )]))
        for (position, item) in items.enumerated() where position % 25 == 0 {
            item.updateMetadata {
                $0.customTitle = "Title \(position)"
                $0.tags = ["tag\(position)"]
            }
        }
        XCTAssertEqual(items.count, 5000)
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let clock = ContinuousClock()
        let start = clock.now
        let index = HistoryIndex(items: items)
        let buildMilliseconds = Double((clock.now - start).components.attoseconds) / 1e15
        add(
            XCTAttachment(string: "index build over 5,000 clips: \(buildMilliseconds) ms (once per first show, sliced)")
        )

        func keystroke(_ query: String) -> [ClipboardItem] {
            let matched = index.matching(HistoryCriteria(searchActive: true, query: query))
            // The shelf slices what is visible; materializing all 5,000 items benchmarks dictionary lookup instead of
            // search.
            return matched.prefix(100).compactMap { byID[$0] }
        }
        _ = keystroke("warm-up")
        var samples: [Double] = []
        for query in ["c", "cl", "cli", "clip", "clip number 4", "clip number 49", "title 25", "@tag50"] {
            var best = Double.infinity
            for _ in 0..<5 {
                let begin = clock.now
                let found = keystroke(query)
                best = min(best, Double((clock.now - begin).components.attoseconds) / 1e15)
                XCTAssertFalse(found.isEmpty, "'\(query)' found nothing")
                if best < 1 { break }
            }
            samples.append(best)
        }
        let slowest = samples.max() ?? 0
        PerfReport.emit("search keystroke over 5,000 clips: slowest \(slowest) ms of \(samples)")
        if !RunEnvironment.isCI {
            XCTAssertLessThan(slowest, 4, "a keystroke over 5,000 clips must leave the frame to SwiftUI")
        }
    }

    /// ⌘[ and ⌘] rebuild the shelf for another collection: the history index narrows to the collection, the clips are
    /// looked up and a plain collection is sorted by its hand order. That work runs on the main thread before the
    /// first frame of the new collection, so it has to leave the frame to SwiftUI. The first switch also opens each
    /// clip's sealed metadata (the hand order lives there), later ones read it from `PreviewTextCache`.
    @MainActor
    func test_collectionSwitch_over5000Items_leavesTheFrameToSwiftUI() throws {
        let context = try makeContext(count: 5000)
        let items = try context.fetch(FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(
            \.timestamp,
            order: .reverse
        )]))
        let collectionID = UUID()
        for (position, item) in items.enumerated() where position % 5 == 0 {
            item.collectionID = collectionID
            item.collectionOrder = position / 5
        }
        let index = HistoryIndex(items: items)
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        PreviewTextCache.shared.clear()

        var previousIDs = items.map(\.id)
        func switchTo(_ collection: UUID?) -> Int {
            let ids = index.matching(HistoryCriteria(collectionID: collection, now: .now))
            _ = ShelfMotion.shouldAnimateChange(from: previousIDs, to: ids)
            previousIDs = ids
            let displayed = ids.prefix(100).compactMap { byID[$0] }
            return displayed.count
        }
        let clock = ContinuousClock()
        func milliseconds(runs: Int = 3, _ body: () -> Int) -> (ms: Double, count: Int) {
            var best = (ms: Double.infinity, count: 0)
            for _ in 0..<runs {
                let begin = clock.now
                let count = body()
                best = (min(best.ms, Double((clock.now - begin).components.attoseconds) / 1e15), count)
            }
            return best
        }
        let cold = milliseconds(runs: 1) { switchTo(collectionID) }
        let warm = milliseconds { switchTo(collectionID) }
        let all = milliseconds { switchTo(nil) }
        XCTAssertEqual(cold.count, 100)
        XCTAssertEqual(all.count, 100)
        PerfReport.emit(
            "collection switch over 5,000 clips: collection of 1,000 cold \(cold.ms) ms, warm \(warm.ms) ms; all \(all.ms) ms"
        )
        if !RunEnvironment.isCI {
            XCTAssertLessThan(cold.ms, 4, "a cold collection switch must stay under a quarter frame")
            XCTAssertLessThan(warm.ms, 4, "a warm collection switch must stay under a quarter frame")
            XCTAssertLessThan(all.ms, 4, "a switch to All must stay under a quarter frame")
        }
    }

    /// Cold app launch at 5,000 clips: `HistoryStore.refresh()` loads all rows from SwiftData and
    /// `HistoryIndex(items:)` builds the packed UTF-8 search arena.
    @MainActor
    func test_coldHistoryStoreLoad_5000Items_underBudget() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let encryption = BlobEncryption()
        for index in 0..<5000 {
            let text = "Cold clip \(index): swift concurrency and clipboard performance benchmark."
            let item = ClipboardItem(
                type: index.isMultiple(of: 10) ? .url : .text,
                previewText: "",
                contentHash: "cold-\(index)",
                byteSize: text.utf8.count,
                deviceID: "perf",
                sequenceNumber: Int64(index),
                isPinned: index.isMultiple(of: 25)
            )
            let aad = BlobEncryption.associatedData(itemID: item.id, field: .preview)
            let envelope = try encryption.encrypt(Data(text.utf8), associatedData: aad)
            item.previewCiphertext = envelope.ciphertext
            item.previewNonce = envelope.nonce
            item.previewAADBound = true
            context.insert(item)
        }
        try context.save()
        PreviewTextCache.shared.clear()

        let store = HistoryStore(container: container)
        let clock = ContinuousClock()
        let refreshStart = clock.now
        store.refresh()
        let refreshMs = Self.milliseconds(clock.now - refreshStart)
        let indexStart = clock.now
        let index = HistoryIndex(items: store.items)
        let indexMs = Self.milliseconds(clock.now - indexStart)

        XCTAssertEqual(store.items.count, 5000)
        XCTAssertFalse(index.matching(HistoryCriteria(searchActive: true, query: "benchmark")).isEmpty)
        PerfReport.emit(
            "macOS cold 5,000-clip load: refresh \(refreshMs) ms, HistoryIndex build \(indexMs) ms, "
                + "total \(refreshMs + indexMs) ms"
        )
        if !RunEnvironment.isCI {
            XCTAssertLessThan(refreshMs + indexMs, 600, "cold 5,000-clip load + index must stay under 600 ms")
        }
    }

    /// Right-clicking a clip card builds the native AppKit `NSMenu` synchronously on the main thread
    /// (transforms, Option alternates, collections, Finder color dots, and SF Symbols). Must stay under 5 ms.
    @MainActor
    func test_nativeCardMenuBuild_under5ms() {
        let collections: [CollectionRef] = (0..<12).map { index in
            CollectionRef(id: UUID(), name: "Board \(index)", symbolName: "folder")
        }
        let items = Self.diverseMenuItems()
        let actions = Self.menuBenchmarkActions()
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 180))

        // Warm SF Symbol lookup caches once as happens on first shelf paint.
        for item in items {
            let card = ClipboardCard(item: item, availableCollections: collections)
            _ = card.buildNativeContextMenu(anchorView: host, actions: actions, useAccessibleColorSubmenu: false)
        }

        let clock = ContinuousClock()
        var samples: [Double] = []
        samples.reserveCapacity(items.count * 5)
        for _ in 0..<5 {
            for item in items {
                let card = ClipboardCard(item: item, availableCollections: collections)
                let start = clock.now
                let menu = card.buildNativeContextMenu(
                    anchorView: host, actions: actions, useAccessibleColorSubmenu: false
                )
                let elapsed = Self.milliseconds(clock.now - start)
                XCTAssertFalse(menu.items.isEmpty)
                samples.append(elapsed)
            }
        }
        samples.sort()
        let median = samples[samples.count / 2]
        let p95 = samples[Int(Double(samples.count - 1) * 0.95)]
        PerfReport.emit("macOS native CardMenu build (8 card kinds, 12 boards): median \(median) ms, p95 \(p95) ms")
        if !RunEnvironment.isCI {
            XCTAssertLessThan(median, 5, "native CardMenu median build must stay under 5 ms")
            XCTAssertLessThan(p95, 10, "native CardMenu p95 build must stay under 10 ms")
        }
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1000.0
            + Double(duration.components.attoseconds) / 1_000_000_000_000_000.0
    }

    private static func diverseMenuItems() -> [ClipboardItem] {
        let secret = ClipboardItem(
            type: .text, previewText: "sk-live-secret-token", contentHash: "m-sec", byteSize: 20,
            deviceID: "perf", sequenceNumber: 6
        )
        secret.sensitivityRaw = "api_key"
        return [
            ClipboardItem(
                type: .text, previewText: "Meet Alex at 3pm tomorrow", contentHash: "m-txt", byteSize: 25,
                deviceID: "perf", sequenceNumber: 1
            ),
            ClipboardItem(
                type: .code, previewText: "func greet() -> Int { return 42 }", contentHash: "m-code", byteSize: 33,
                deviceID: "perf", sequenceNumber: 2
            ),
            ClipboardItem(
                type: .url, previewText: "https://copypesto.net/guide/sync", contentHash: "m-url", byteSize: 32,
                deviceID: "perf", sequenceNumber: 3
            ),
            ClipboardItem(
                type: .color, previewText: "#2F8B4C", contentHash: "m-col", byteSize: 7,
                deviceID: "perf", sequenceNumber: 4
            ),
            ClipboardItem(
                type: .file, previewText: "/Users/example/Report.pdf", contentHash: "m-file", byteSize: 25,
                deviceID: "perf", sequenceNumber: 5
            ),
            secret,
            ClipboardItem(
                type: .image, previewText: "1920×1080 PNG", contentHash: "m-img", byteSize: 120_000,
                deviceID: "perf", sequenceNumber: 7
            ),
            ClipboardItem(
                type: .text, previewText: "{\"status\":\"ok\",\"count\":42}", contentHash: "m-json", byteSize: 27,
                deviceID: "perf", sequenceNumber: 8
            )
        ]
    }

    @MainActor
    private static func menuBenchmarkActions() -> CardActions {
        var actions = CardActions()
        actions.paste = { _ in }
        actions.pasteAs = { _, _ in }
        actions.pasteAsFile = { _ in }
        actions.copy = { _ in }
        actions.copyTransformed = { _, _ in }
        actions.copyAsFile = { _ in }
        actions.copyText = { _, _ in }
        actions.copyRecognizedText = { _ in true }
        actions.recognizedTextOffered = { _ in true }
        actions.quickLook = { _ in }
        actions.saveImage = { _ in }
        actions.saveImageAs = { _ in }
        actions.share = { _, _ in }
        actions.entityAction = { _ in }
        actions.aiAction = { _, _ in }
        actions.togglePin = { _ in }
        actions.moveToCollection = { _, _ in }
        actions.newCollection = { _ in }
        actions.setMark = { _, _ in }
        actions.editText = { _ in }
        actions.showDetails = { _ in }
        actions.assignHotkey = { _, _ in }
        actions.setExpiry = { _, _ in }
        actions.toggleSensitive = { _ in }
        actions.treatAsSecret = { _ in }
        actions.notASecret = { _ in }
        actions.alwaysCoverApp = { _ in }
        actions.delete = { _ in }
        return actions
    }
}
