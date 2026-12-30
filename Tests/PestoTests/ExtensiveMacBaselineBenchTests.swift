// SPDX-License-Identifier: MIT
import AppKit
import CryptoKit
import Darwin
import Foundation
import PestoCore
import SwiftData
import Synchronization
import XCTest
@testable import Pesto

/// Extensive real-blob macOS baseline benchmark suite (run in `-configuration Profile`).
///
/// Covers the high-signal non-scroll user hotspots identified in the v1.14.0 smoothness audit:
/// 1. Native right-click `buildNativeContextMenu` + `menuWillOpen` with real encrypted blobs and production actions
/// 2. Quick Look `prepareFile` scrubbing across mixed large encrypted clips
/// 3. Drag-and-drop `CardDragPayloadBuilder.makeSession` lift on large encrypted image & text clips
/// 4. 5,000-clip live search typing (`@code release checklist`) & rapid backspace tail latency
/// 5. 1,200-clip `RealisticSeed` History Lock → Unlock cold index rebuild & footprint
/// 6. Cross-surface QuickInsert + Widget snapshot write-amplification & extension decode headroom (AutoFill / Widget)
@MainActor
final class ExtensiveMacBaselineBenchTests: XCTestCase {
    struct LatencyStats {
        let p50: Double
        let p95: Double
        let max: Double
    }

    struct MenuCase {
        let name: String
        let item: ClipboardItem
        let actions: CardActions
    }

    static func ms(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1000.0
            + Double(duration.components.attoseconds) / 1_000_000_000_000_000.0
    }

    static func stats(_ samples: [Double]) -> LatencyStats {
        let sorted = samples.sorted()
        guard !sorted.isEmpty else { return LatencyStats(p50: 0, p95: 0, max: 0) }
        let p50 = sorted[sorted.count / 2]
        let p95 = sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))]
        return LatencyStats(p50: p50, p95: p95, max: sorted[sorted.count - 1])
    }

    static func logicalWriteBytes() -> UInt64 {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, rebound)
            }
        }
        return result == 0 ? info.ri_logical_writes : 0
    }

    func measureFootprintGrowth(_ work: () throws -> Void) rethrows -> Int {
        let baseline = PeakMemory.footprintBytes()
        let peak = Mutex(baseline)
        let running = Mutex(true)
        let sampler = Thread {
            while running.withLock({ $0 }) {
                let now = PeakMemory.footprintBytes()
                peak.withLock { $0 = max($0, now) }
                usleep(500)
            }
        }
        sampler.start()
        defer { running.withLock { $0 = false } }
        try work()
        let after = PeakMemory.footprintBytes()
        peak.withLock { $0 = max($0, after) }
        return max(0, peak.withLock { $0 } - baseline)
    }

    override func tearDown() {
        PreviewTextCache.shared.clear()
        BarcodeDetector.clearCache()
        super.tearDown()
    }

    func emit(_ line: String) {
        PerfReport.emit("EXTENSIVE_MAC \(line)")
        let attachment = XCTAttachment(string: line)
        attachment.name = "ExtensiveMacBench"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: 1. Native Right-Click Context Menu Build + menuWillOpen (Real Encrypted Blobs)

    func test_01_whenBuildingNativeContextMenuWithRealBlobs_thenAllArchetypesAreMeasured() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let encryption = BlobEncryption()
        let boards = (0..<12).map { CollectionRef(id: UUID(), name: "Collection \($0)", symbolName: "folder") }
        let fixture = try buildMenuCases(in: context, container: container, encryption: encryption)
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 180))
        let clock = ContinuousClock()

        for menuCase in fixture.cases {
            var samples: [Double] = []
            var cold = 0.0
            for iter in 0..<6 {
                if iter == 0 {
                    PreviewTextCache.shared.clear()
                    BarcodeDetector.clearCache()
                }
                let card = ClipboardCard(item: menuCase.item, availableCollections: boards)
                let start = clock.now
                let menu = card.buildNativeContextMenu(
                    anchorView: host, actions: menuCase.actions, useAccessibleColorSubmenu: false
                )
                let elapsed = Self.ms(clock.now - start)
                XCTAssertFalse(menu.items.isEmpty)
                if iter == 0 { cold = elapsed } else { samples.append(elapsed) }
            }
            let summary = Self.stats(samples)
            emit(
                String(
                    format: "context_menu[%@] cold=%.2fms p50=%.2fms p95=%.2fms max=%.2fms",
                    menuCase.name, cold, summary.p50, summary.p95, summary.max
                )
            )
        }
        await measureMenuWillOpenBarcodeStall(
            imageItem: fixture.imageItem, pngByteCount: fixture.pngBytes,
            boards: boards, container: container, host: host
        )
    }

    private func measureMenuWillOpenBarcodeStall(
        imageItem: ClipboardItem,
        pngByteCount: Int,
        boards: [CollectionRef],
        container: ModelContainer,
        host: NSView
    ) async {
        let actions = Self.productionMenuActions(container: container)
        let clock = ContinuousClock()
        var openSamples: [Double] = []
        for _ in 0..<5 {
            BarcodeDetector.clearCache()
            let card = ClipboardCard(item: imageItem, availableCollections: boards)
            let menu = card.buildNativeContextMenu(
                anchorView: host, actions: actions, useAccessibleColorSubmenu: false
            )
            let start = clock.now
            menu.delegate?.menuWillOpen?(menu)
            // Yield once so the @MainActor task scheduled by `onWillOpen` kicks off off-main barcode decoding.
            await Task.yield()
            let elapsed = Self.ms(clock.now - start)
            menu.delegate?.menuDidClose?(menu)
            openSamples.append(elapsed)
        }
        let openStats = Self.stats(openSamples)
        emit(
            String(
                format: "context_menu_willOpen[png_%dKB] p50=%.2fms p95=%.2fms max=%.2fms",
                pngByteCount / 1024, openStats.p50, openStats.p95, openStats.max
            )
        )
    }

    // MARK: 2. Quick Look Scrub (prepareFile across mixed encrypted clips)

    func test_02_whenScrubbingQuickLookAcrossMixedEncryptedClips_thenPrepareFileLatencyIsMeasured() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let encryption = BlobEncryption()
        let pngNoisy = try Self.makeSynthetic1080pPNG()
        let json512K = Data(Self.makeLargeJSON(targetBytes: 512_000).utf8)
        let text200K = Data(String(repeating: "Pesto Quick Look scrub line — 0123456789\n", count: 5000).utf8)

        var items: [ClipboardItem] = []
        for idx in 0..<10 {
            let spec = switch idx % 3 {
            case 0:
                EncryptedItemSpec(
                    type: .image, preview: "1920×1080 PNG", payload: pngNoisy, mimeType: "public.png", seq: Int64(idx)
                )
            case 1:
                EncryptedItemSpec(
                    type: .code, preview: "Large JSON", payload: json512K,
                    mimeType: "public.utf8-plain-text", seq: Int64(idx)
                )
            default:
                EncryptedItemSpec(
                    type: .text, preview: "200 KB log", payload: text200K,
                    mimeType: "public.utf8-plain-text", seq: Int64(idx)
                )
            }
            try items.append(makeEncryptedItem(spec, in: context, encryption: encryption))
        }
        try context.save()

        let controller = QuickLookPreviewController()
        defer { controller.close() }
        let clock = ContinuousClock()
        var perStep: [Double] = []
        let totalStart = clock.now
        for item in items {
            let stepStart = clock.now
            XCTAssertNotNil(controller.prepareFile(for: item))
            perStep.append(Self.ms(clock.now - stepStart))
        }
        let totalMs = Self.ms(clock.now - totalStart)
        controller.close()
        let summary = Self.stats(perStep)
        emit(
            String(
                format: "quicklook_scrub[10_mixed_clips] total=%.2fms p50=%.2fms p95=%.2fms max=%.2fms",
                totalMs, summary.p50, summary.p95, summary.max
            )
        )
    }

    // MARK: 3. Drag-and-Drop Lift (`CardDragPayloadBuilder.makeSession` zero-decrypt lift)

    func test_03_whenLiftingDragProvidersOnLargeEncryptedClips_thenDragStartStallIsMeasured() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let encryption = BlobEncryption()
        let pngNoisy = try Self.makeSynthetic1080pPNG()
        let text200K = Data(String(repeating: "Dragged text block for Pesto drag lift bench.\n", count: 4500).utf8)

        let imageItem = try makeEncryptedItem(
            EncryptedItemSpec(
                type: .image, preview: "1920×1080 PNG", payload: pngNoisy, mimeType: "public.png", seq: 1
            ),
            in: context, encryption: encryption
        )
        let textItem = try makeEncryptedItem(
            EncryptedItemSpec(
                type: .text, preview: "200 KB text", payload: text200K, mimeType: "public.utf8-plain-text", seq: 2
            ),
            in: context, encryption: encryption
        )
        let multiItems = try makeMultiDragItems(
            pngNoisy: pngNoisy, text200K: text200K, in: context, encryption: encryption
        )
        try context.save()

        let clock = ContinuousClock()
        var imgSamples: [Double] = []
        var txtSamples: [Double] = []
        var multiSamples: [Double] = []
        for _ in 0..<8 {
            imgSamples.append(measureDragLift(entries: [
                .init(item: imageItem, allowsExternal: true, offersFile: true, resolvePolicy: { nil })
            ], clock: clock))
            txtSamples.append(measureDragLift(entries: [
                .init(item: textItem, allowsExternal: true, offersFile: false, resolvePolicy: { nil })
            ], clock: clock))
            multiSamples.append(measureDragLift(entries: multiItems.map { item in
                .init(item: item, allowsExternal: true, offersFile: item.type == .image, resolvePolicy: { nil })
            }, clock: clock))
        }
        let imgStats = Self.stats(imgSamples)
        let txtStats = Self.stats(txtSamples)
        let multiStats = Self.stats(multiSamples)
        let fmt = "drag_lift[png_%dKB] p50=%.2fms p95=%.2fms max=%.2fms | "
            + "drag_lift[text_200KB] p50=%.2fms p95=%.2fms max=%.2fms | "
            + "drag_lift[multi_25] p50=%.2fms p95=%.2fms max=%.2fms"
        emit(
            String(
                format: fmt, pngNoisy.count / 1024, imgStats.p50, imgStats.p95, imgStats.max,
                txtStats.p50, txtStats.p95, txtStats.max,
                multiStats.p50, multiStats.p95, multiStats.max
            )
        )
    }

    private func makeMultiDragItems(
        pngNoisy: Data,
        text200K: Data,
        in context: ModelContext,
        encryption: BlobEncryption
    ) throws
    -> [ClipboardItem] {
        var result: [ClipboardItem] = []
        result.reserveCapacity(25)
        for idx in 0..<25 {
            let isImage = idx % 5 == 0
            let spec = EncryptedItemSpec(
                type: isImage ? .image : .text,
                preview: "Multi drag \(idx)",
                payload: isImage ? pngNoisy : text200K,
                mimeType: isImage ? "public.png" : "public.utf8-plain-text",
                seq: Int64(10 + idx)
            )
            try result.append(makeEncryptedItem(spec, in: context, encryption: encryption))
        }
        return result
    }

    private func measureDragLift(entries: [CardDragPayloadBuilder.Entry], clock: ContinuousClock) -> Double {
        let start = clock.now
        let session = CardDragPayloadBuilder.makeSession(
            entries: entries, previewImage: nil, originInView: .zero, host: .shelf, appState: nil
        )
        let elapsed = Self.ms(clock.now - start)
        guard let session else {
            XCTFail("Expected non-nil drag session for \(entries.count) entries")
            return elapsed
        }
        XCTAssertEqual(session.items.count, entries.count)
        XCTAssertEqual(session.draggedIDs.count, entries.count)
        return elapsed
    }

    // MARK: 4. Live Search Typing + Rapid Backspace at 5,000 Clips

    func test_04_whenTypingAndBackspacingLiveSearchAt5000Clips_thenKeystrokeTailLatencyIsMeasured() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let encryption = BlobEncryption()
        for idx in 0..<5000 {
            let text = idx % 7 == 0
                ? "func releaseChecklist_\(idx)() -> Bool { return true }"
                : "Clip \(idx): Pesto clipboard history benchmark note with basil, garlic, and sync metadata."
            let item = ClipboardItem(
                type: idx % 7 == 0 ? .code : .text,
                previewText: "",
                contentHash: "ls-\(idx)",
                byteSize: text.utf8.count,
                deviceID: "bench",
                sequenceNumber: Int64(idx)
            )
            let aad = BlobEncryption.associatedData(itemID: item.id, field: .preview)
            let env = try encryption.encrypt(Data(text.utf8), associatedData: aad)
            item.previewCiphertext = env.ciphertext
            item.previewNonce = env.nonce
            item.previewAADBound = true
            context.insert(item)
        }
        try context.save()
        let items = try context.fetch(
            FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        )
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })

        let clock = ContinuousClock()
        let idxStart = clock.now
        let index = HistoryIndex(items: items)
        let idxMs = Self.ms(clock.now - idxStart)

        let fullQuery = "@code release checklist"
        let typedQueries = (1...fullQuery.count).map { String(fullQuery.prefix($0)) }
        let backspaceQueries = stride(from: fullQuery.count - 1, through: 0, by: -1).map {
            String(fullQuery.prefix($0))
        }

        let typeSamples = typedQueries.map { query -> Double in
            let start = clock.now
            let ids = index.matching(HistoryCriteria(searchActive: !query.isEmpty, query: query))
            _ = ids.prefix(100).compactMap { byID[$0] }
            return Self.ms(clock.now - start)
        }
        let backSamples = backspaceQueries.map { query -> Double in
            let start = clock.now
            let ids = index.matching(HistoryCriteria(searchActive: !query.isEmpty, query: query))
            _ = ids.prefix(100).compactMap { byID[$0] }
            return Self.ms(clock.now - start)
        }
        let tStats = Self.stats(typeSamples)
        let bStats = Self.stats(backSamples)
        let fmt = "search_5000 index_build=%.1fms | type('@code release checklist') "
            + "p50=%.2fms p95=%.2fms max=%.2fms | backspace p50=%.2fms p95=%.2fms max=%.2fms"
        emit(
            String(
                format: fmt, idxMs, tStats.p50, tStats.p95, tStats.max, bStats.p50, bStats.p95, bStats.max
            )
        )
    }

    // MARK: 5 & 6. RealisticSeed (1,200 Clips) Lock/Unlock Rebuild + Cross-Surface Write Storm

    func test_05_whenRunningRealisticSeedUnlockAndCrossSurfaceStorm_thenDiskWritesAndExtensionHeadroomAreMeasured()
        async throws
    {
        let container = try ModelContainerSetup.makeInMemory()
        let clock = ContinuousClock()
        let seedStart = clock.now
        let seedDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-seed-files-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: seedDir) }
        let savedLockedCollections = AppDefaults.store.value(for: Setting.lockedCollections)
        defer { AppDefaults.store.set(savedLockedCollections, for: Setting.lockedCollections) }
        let env = StorageEnvironment.testing { config in
            config.linkPreviews = LinkPreviewImageStore(
                directory: seedDir.appendingPathComponent("link-previews", isDirectory: true)
            )
            config.recognizedTexts = RecognizedTextStore(
                directory: seedDir.appendingPathComponent("recognized-text", isDirectory: true)
            )
        }
        let storage = StorageService(modelContainer: container, environment: env)
        let seededCount = try await RealisticSeed.install(
            container: container, service: storage, count: RealisticSeed.macCount,
            showsRemoteOrigin: false, fileRoot: seedDir
        )
        let seedMs = Self.ms(clock.now - seedStart)
        XCTAssertEqual(seededCount, RealisticSeed.macCount)

        PreviewTextCache.shared.clear()
        var unlockMs = 0.0
        let unlockFootprintBytes = try measureFootprintGrowth {
            let start = clock.now
            let context = ModelContext(container)
            let fetched = try context.fetch(
                FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
            )
            let index = HistoryIndex(items: fetched)
            XCTAssertFalse(index.matching(HistoryCriteria(now: .now)).prefix(100).isEmpty)
            unlockMs = Self.ms(clock.now - start)
        }
        emit(
            String(
                format: "realistic_1200 seed=%.0fms | lock_unlock_rebuild=%.1fms footprint_delta=%.1fMB",
                seedMs, unlockMs, Double(unlockFootprintBytes) / 1_048_576.0
            )
        )
        try measureCrossSurfaceWriteStorm(in: container, recognizedTexts: env.recognizedTexts)
    }
}
