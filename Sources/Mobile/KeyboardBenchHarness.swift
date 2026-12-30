// SPDX-License-Identifier: MIT
#if DEBUG || PESTO_TEST_HOOKS
import CryptoKit
import Darwin
import Foundation
import ImageIO
import os
import PestoCore
import SwiftData
import UIKit

/// Isolated, zero-personal-data benchmark of every stage `KeyboardViewController.open(_:)` executes on cold/warm
/// launch, search, thumbnail predecode, specimen evaluation, and GIF playback against a near-cap `QuickInsertFile`
/// built from the 1,200-clip `RealisticSeed`.
enum KeyboardBenchHarness {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "KeyboardBench")

    private struct StageMetrics {
        var fileBytes = 0
        var entryCount = 0
        var thumbCount = 0
        var gifCount = 0
        var readSetMs: [Double] = []
        var readAdditionsMs: [Double] = []
        var buildMenuMs: [Double] = []
        var predecodeThumbsMs: [Double] = []
        var specimenSweepMs: [Double] = []
        var coldSearchMs: [Double] = []
        var warmSearchMs: [Double] = []
        var gifOpenAndFirstFrameMs: [Double] = []
        var peakFootprintDeltaMB: Double = 0
    }

    private struct FixtureInfo {
        let fileBytes: Int
        let entryCount: Int
        let thumbCount: Int
        let gifCount: Int
    }

    @MainActor
    static func prepareLiveSandbox(state: MobileAppState) async -> String {
        guard let container = state.historyContainer else { return "LIVE_KB_SANDBOX ERROR: no container" }
        do {
            let (root, key) = try KeyboardBenchSandbox.prepare()
            let fixture = try await buildFixture(
                container: container, sourceApps: state.sourceApps, peerNames: state.peerDeviceNames,
                root: root, key: key
            )
            try KeyboardBenchSandbox.markActive(in: root, ttlSeconds: 240)
            return "LIVE_KB_SANDBOX_READY file=\(fixture.fileBytes / 1024)KB "
                + "clips=\(fixture.entryCount) thumbs=\(fixture.thumbCount) gifs=\(fixture.gifCount)"
        } catch {
            KeyboardBenchSandbox.cleanup()
            return "LIVE_KB_SANDBOX ERROR: \(error.localizedDescription)"
        }
    }

    @MainActor
    static func readAndCleanupLiveSandbox() -> String {
        let metrics = KeyboardBenchSandbox.readMetrics()
        KeyboardBenchSandbox.cleanup()
        guard !metrics.isEmpty else {
            return "LIVE_KB_APPEX_EMPTY (0 appearances recorded)"
        }
        let lines = metrics.enumerated().map { idx, metric in
            String(
                format: "open#%d(cold=%d age=%.0fms didLoad=%.1fms key=%.1fms file=%.1fms "
                    + "add=%.1fms menu=%.1fms pre6=%.1fms open=%.1fms firstRender=%.1fms "
                    + "ram=%.1fMB avail=%.1fMB liveVC=%d clips=%d)",
                idx + 1, metric.isCold ? 1 : 0, metric.procAgeMs, metric.viewDidLoadMs,
                metric.keyFetchMs, metric.fileOpenMs, metric.additionsOpenMs, metric.menuBuildMs,
                metric.predecode6Ms, metric.totalOpenMs, metric.firstRenderMs,
                metric.physFootprintMB, metric.availableMemoryMB, metric.liveVCCount, metric.entryCount
            )
        }
        return "LIVE_KB_APPEX count=\(metrics.count) | " + lines.joined(separator: " ; ")
    }

    @MainActor
    static func run(state: MobileAppState) async -> String {
        guard let container = state.historyContainer else { return "KEYBOARD_BENCH ERROR: no container" }
        let benchRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-kb-bench-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: benchRoot) }
        do {
            try FileManager.default.createDirectory(at: benchRoot, withIntermediateDirectories: true)
            let key = SymmetricKey(size: .bits256)
            let fixture = try await buildFixture(
                container: container, sourceApps: state.sourceApps, peerNames: state.peerDeviceNames,
                root: benchRoot, key: key
            )
            let metrics = try await measureStages(fixture: fixture, root: benchRoot, key: key)
            let summary = formatSummary(metrics)
            logger.notice("\(summary, privacy: .public)")
            return summary
        } catch {
            let failure = "KEYBOARD_BENCH ERROR: \(error.localizedDescription)"
            logger.error("\(failure, privacy: .public)")
            return failure
        }
    }

    @MainActor
    private static func buildFixture(
        container: ModelContainer,
        sourceApps: SourceAppCatalogStore,
        peerNames: [String: String],
        root: URL,
        key: SymmetricKey
    ) async throws
    -> FixtureInfo {
        let options = QuickInsertSelection.Options(
            collectionMode: .all,
            lockedCollectionIDs: LockedCollections.current(),
            keyboardEnabled: true,
            autoFillEnabled: true
        )
        let catalogColors = sourceApps.colorsByBundleID
        let iconsByBundleID = Dictionary(
            uniqueKeysWithValues: RealisticSeed.sourceApps.map { ($0.bundleID, $0.iconData) }
        )
        let device = CardFootLineView.device
        let baseSet = try QuickInsertSelection.set(
            in: ModelContext(container), now: .now, options: options,
            source: { CardFootLine.source(CardFootLine.origin(of: $0, peerDeviceNames: peerNames), device: device) },
            sourceApp: { item in
                let look = item.sourceAppLook
                guard look.colorHex == nil, let id = look.bundleID, let color = catalogColors[id] else { return look }
                return SourceAppLook(bundleID: id, colorHex: color)
            },
            cleanTextCache: QuickInsertSelection.CleanTextCache()
        )
        .attachingAppIcons { iconsByBundleID[$0] }
        let rawSet = Self.appendingTinyCollection(to: baseSet)

        let file = QuickInsertFile(root: root)
        try file.write(rawSet, with: key)
        let fileBytes = (try? FileManager.default.attributesOfItem(atPath: file.url.path)[.size] as? Int) ?? 0

        let thumbs = QuickInsertThumbStore(root: root)
        MobileAppState.syncThumbnailsNow(for: rawSet, in: ModelContext(container), store: thumbs, key: key)
        let thumbCount = (try? FileManager.default.contentsOfDirectory(atPath: thumbs.directory.path).count) ?? 0

        let gifs = QuickInsertGIFStore(root: root)
        let wantedGIFs = MobileAppState.wantedAnimatedGIFs(for: rawSet, in: ModelContext(container))
        try gifs.sync(wanted: wantedGIFs, with: key)
        let gifCount = (try? FileManager.default.contentsOfDirectory(atPath: gifs.directory.path).count) ?? 0

        var additions = KeyboardAdditions()
        for itemIndex in 0..<KeyboardAdditions.maxItems {
            let entry = QuickInsertEntry(
                id: UUID(), section: .recent, kind: .text, title: "Added #\(itemIndex)",
                text: "Quick keyboard addition #\(itemIndex) saved while typing in Messages.",
                expandsOnInsert: false,
                date: .now.addingTimeInterval(Double(itemIndex + 1))
            )
            additions = additions.adding(KeyboardAddition(entry: entry, inboxFile: "pending-\(itemIndex).inbox"))
        }
        try KeyboardAdditionsFile(root: root).write(additions, setKey: key)

        return FixtureInfo(
            fileBytes: fileBytes, entryCount: rawSet.entries.count, thumbCount: thumbCount, gifCount: gifCount
        )
    }

    private static func appendingTinyCollection(to baseSet: QuickInsertSet) -> QuickInsertSet {
        let tinyIDs = Array(baseSet.entries.dropFirst(min(30, max(0, baseSet.entries.count - 2))).prefix(2).map(\.id))
        guard !tinyIDs.isEmpty else { return baseSet }
        var collections = baseSet.collections
        collections.insert(
            QuickInsertCollection(
                id: UUID(uuidString: "5E3D0A52-0000-4000-9900-000000000001") ?? UUID(),
                name: "Tiny",
                symbolName: "star.fill",
                color: "#D97706",
                entryIDs: tinyIDs
            ),
            at: 0
        )
        return QuickInsertSet(
            createdAt: baseSet.createdAt, entries: baseSet.entries, collections: collections,
            returnsAfterInsert: baseSet.returnsAfterInsert, accent: baseSet.accent,
            keyboardSize: baseSet.keyboardSize, keyboardEnabled: baseSet.keyboardEnabled,
            autoFillEnabled: baseSet.autoFillEnabled, isLocked: baseSet.isLocked,
            expiresAt: baseSet.expiresAt, appIcons: baseSet.appIcons,
            capture: baseSet.capture, asksWithModel: baseSet.asksWithModel,
            hidesWhileCaptured: baseSet.hidesWhileCaptured
        )
    }

    // swiftlint:disable:next function_body_length
    private static func measureStages(
        fixture: FixtureInfo,
        root: URL,
        key: SymmetricKey
    ) async throws
    -> StageMetrics {
        try await Task.detached(priority: .userInitiated) {
            var metrics = StageMetrics(
                fileBytes: fixture.fileBytes,
                entryCount: fixture.entryCount,
                thumbCount: fixture.thumbCount,
                gifCount: fixture.gifCount
            )
            let file = QuickInsertFile(root: root)
            let additionsFile = KeyboardAdditionsFile(root: root)
            let thumbs = QuickInsertThumbStore(root: root)
            let gifs = QuickInsertGIFStore(root: root)
            let clock = ContinuousClock()
            let baseMB = currentFootprintMB()

            for _ in 0..<5 {
                CardSpecimen.clearCache()
                let beforeMB = currentFootprintMB()
                let (set, readMs) = try measureThrowingMs(clock) { try file.read(with: key) }
                metrics.readSetMs.append(readMs)

                let (additions, addMs) = try measureThrowingMs(clock) { try additionsFile.read(setKey: key) }
                metrics.readAdditionsMs.append(addMs)

                let now = Date.now
                let shown = set.showing(additions.items, at: now)
                let (menu, menuMs) = measureMs(clock) { KeyboardMenu(hasFullAccess: true, now: now) { shown } }
                metrics.buildMenuMs.append(menuMs)

                let allEntries = menu.entries(for: .all)
                let firstWindow = allEntries
                    .filter { $0.kind == .image && ($0.thumbnailRevision != nil || $0.thumbnail != nil) }
                    .prefix(6)
                let (_, thumbMs) = measureMs(clock) {
                    for entry in firstWindow {
                        if let data = thumbs.thumbnail(for: entry, key: key) {
                            _ = decodeThumbWithBackdrop(data)
                        }
                    }
                }
                metrics.predecodeThumbsMs.append(thumbMs)

                let cardSize = CGSize(width: 152, height: 110)
                let (_, specimenMs) = measureMs(clock) {
                    for entry in allEntries.prefix(60) {
                        _ = CardFace.decide(CardFace.Input(
                            type: entry.kind,
                            text: entry.text,
                            isConcealed: false,
                            isTemplate: entry.expandsOnInsert,
                            detectedLanguage: entry.detectedLanguage,
                            entityHint: entry.entityHint,
                            pictureAspect: entry.kind == .image ? 1.5 : nil,
                            isAnimated: entry.isAnimated,
                            isScreenCapture: ScreenCaptureApps.isCapture(
                                sourceBundleID: entry.sourceBundleID, signals: entry.pictureSignals
                            ),
                            hasTransparency: entry.pictureSignals?.hasTransparency == true,
                            cardSize: cardSize
                        ))
                    }
                }
                metrics.specimenSweepMs.append(specimenMs)

                let (_, coldMs) = measureMs(clock) { menu.entries(matching: "pesto") }
                metrics.coldSearchMs.append(coldMs)

                let (_, warmMs) = measureMs(clock) { menu.entries(matching: "basil") }
                metrics.warmSearchMs.append(warmMs)

                if let gifEntry = allEntries.first(where: \.isAnimated) {
                    let (_, gifMs) = measureMs(clock) {
                        if let data = gifs.open(id: gifEntry.id, revision: gifEntry.thumbnailRevision, key: key),
                           let source = CGImageSourceCreateWithData(data as CFData, nil)
                        {
                            let opts: [CFString: Any] = [
                                kCGImageSourceCreateThumbnailFromImageAlways: true,
                                kCGImageSourceCreateThumbnailWithTransform: true,
                                kCGImageSourceShouldCacheImmediately: true,
                                kCGImageSourceThumbnailMaxPixelSize: 480
                            ]
                            _ = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
                        }
                    }
                    metrics.gifOpenAndFirstFrameMs.append(gifMs)
                }
                let afterMB = currentFootprintMB()
                let delta = max(0, afterMB - min(baseMB, beforeMB))
                metrics.peakFootprintDeltaMB = max(metrics.peakFootprintDeltaMB, delta)
            }
            return metrics
        }.value
    }

    private static func decodeThumbWithBackdrop(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 240
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) else { return nil }
        let backdropOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 10
        ]
        _ = CGImageSourceCreateThumbnailAtIndex(source, 0, backdropOpts as CFDictionary)
        return UIImage(cgImage: cg).preparingForDisplay()
    }

    private static func measureThrowingMs<T>(_ clock: ContinuousClock, _ body: () throws -> T) throws -> (T, Double) {
        let start = clock.now
        let value = try body()
        let elapsed = start.duration(to: clock.now)
        let ms = Double(elapsed.components.seconds) * 1000.0
            + Double(elapsed.components.attoseconds) / 1_000_000_000_000_000.0
        return (value, ms)
    }

    private static func measureMs<T>(_ clock: ContinuousClock, _ body: () -> T) -> (T, Double) {
        let start = clock.now
        let value = body()
        let elapsed = start.duration(to: clock.now)
        let ms = Double(elapsed.components.seconds) * 1000.0
            + Double(elapsed.components.attoseconds) / 1_000_000_000_000_000.0
        return (value, ms)
    }

    private static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    private static func currentFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / (1024 * 1024)
    }

    private static func formatSummary(_ metrics: StageMetrics) -> String {
        let totalOpen = median(metrics.readSetMs) + median(metrics.readAdditionsMs)
            + median(metrics.buildMenuMs) + median(metrics.predecodeThumbsMs)
        return String(
            format: "KEYBOARD_BENCH file=%dKB clips=%d thumbs=%d gifs=%d | "
                + "open_total=%.1fms (readSet=%.1fms additions=%.1fms menu=%.1fms predecode6=%.1fms) | "
                + "specimen60=%.1fms | search_cold=%.1fms search_warm=%.2fms | "
                + "gif_open+frame=%.1fms | peak_delta=%.1fMB",
            metrics.fileBytes / 1024, metrics.entryCount, metrics.thumbCount, metrics.gifCount,
            totalOpen, median(metrics.readSetMs), median(metrics.readAdditionsMs), median(metrics.buildMenuMs),
            median(metrics.predecodeThumbsMs), median(metrics.specimenSweepMs),
            median(metrics.coldSearchMs), median(metrics.warmSearchMs),
            median(metrics.gifOpenAndFirstFrameMs), metrics.peakFootprintDeltaMB
        )
    }
}
#endif
