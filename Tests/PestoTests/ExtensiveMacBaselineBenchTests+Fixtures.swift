// SPDX-License-Identifier: MIT
import AppKit
import CryptoKit
import Foundation
import PestoCore
import SwiftData
import XCTest
@testable import Pesto

extension ExtensiveMacBaselineBenchTests {
    struct EncryptedItemSpec {
        let type: ClipboardType
        let preview: String
        let payload: Data
        let mimeType: String
        var richPayload: Data?
        var sensitivity: String?
        var ogThumbnail: Data?
        let seq: Int64
    }

    struct MenuFixtureSet {
        let cases: [MenuCase]
        let imageItem: ClipboardItem
        let pngBytes: Int
    }

    func makeEncryptedItem(
        _ spec: EncryptedItemSpec,
        in context: ModelContext,
        encryption: BlobEncryption
    ) throws
    -> ClipboardItem {
        let item = ClipboardItem(
            type: spec.type,
            previewText: "",
            contentHash: "ext-\(spec.seq)-\(UUID().uuidString.prefix(6))",
            byteSize: spec.payload.count,
            deviceID: "bench",
            sequenceNumber: spec.seq
        )
        let previewAAD = BlobEncryption.associatedData(itemID: item.id, field: .preview)
        let previewEnv = try encryption.encrypt(Data(spec.preview.utf8), associatedData: previewAAD)
        item.previewCiphertext = previewEnv.ciphertext
        item.previewNonce = previewEnv.nonce
        item.previewAADBound = true
        item.sensitivityRaw = spec.sensitivity
        item.ogImageThumbnail = spec.ogThumbnail

        let blobAAD = BlobEncryption.associatedData(itemID: item.id, field: .blob)
        let blobEnv = try encryption.encrypt(spec.payload, associatedData: blobAAD)
        var richCipher: Data?
        var richNonce: Data?
        if let richPayload = spec.richPayload {
            let richEnv = try encryption.encrypt(richPayload, associatedData: blobAAD)
            richCipher = richEnv.ciphertext
            richNonce = richEnv.nonce
        }
        let blob = ClipboardBlob(
            encryptedData: blobEnv.ciphertext,
            nonceData: blobEnv.nonce,
            mimeType: spec.mimeType,
            encryptedRichData: richCipher,
            richNonceData: richNonce
        )
        blob.aadBound = true
        item.blob = blob
        context.insert(item)
        return item
    }

    func buildMenuCases(
        in context: ModelContext,
        container: ModelContainer,
        encryption: BlobEncryption
    ) throws
    -> MenuFixtureSet {
        let json512K = Self.makeLargeJSON(targetBytes: 512_000)
        let html512K = Self.makeLargeHTML(targetBytes: 512_000)
        let pngNoisy = try Self.makeSynthetic1080pPNG()
        let urlText = "https://copypesto.net/guide/sync — email ops@copypesto.net, "
            + "call +1 (415) 555-0192, ship 1Z999AA10123456784 to 1 Infinite Loop, Cupertino, CA 95014"
        let filePaths = "/tmp/nonexistent-a.pdf\n/tmp/nonexistent-b.png\n/System/Library/CoreServices/Finder.app"
        let jwtText = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9."
            + "eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IlBlc3RvIn0."
            + "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"

        let specs: [(String, EncryptedItemSpec)] = try [
            ("json_512KB", EncryptedItemSpec(
                type: .code, preview: String(json512K.prefix(400)),
                payload: Data(json512K.utf8), mimeType: "public.utf8-plain-text", seq: 1
            )),
            ("html_512KB", EncryptedItemSpec(
                type: .text, preview: "Release Report — table of 4,000 metrics",
                payload: Data("Release Report plain text".utf8), mimeType: "public.utf8-plain-text",
                richPayload: JSONEncoder().encode(RichTextPayload(html: Data(html512K.utf8))), seq: 2
            )),
            ("png_1080p_noisy_\(pngNoisy.count / 1024)KB", EncryptedItemSpec(
                type: .image, preview: "1920×1080 PNG", payload: pngNoisy, mimeType: "public.png", seq: 3
            )),
            ("url_entities_og", EncryptedItemSpec(
                type: .url, preview: urlText, payload: Data(urlText.utf8), mimeType: "public.utf8-plain-text",
                ogThumbnail: Data(repeating: 0xAA, count: 4096), seq: 4
            )),
            ("files_3paths", EncryptedItemSpec(
                type: .file, preview: filePaths, payload: Data(filePaths.utf8), mimeType: "public.file-url", seq: 5
            )),
            ("secret_jwt", EncryptedItemSpec(
                type: .text, preview: "eyJhbGci...EjXk", payload: Data(jwtText.utf8),
                mimeType: "public.utf8-plain-text", sensitivity: "jwt", seq: 6
            ))
        ]
        let actions = Self.productionMenuActions(container: container)
        var builtCases: [MenuCase] = []
        var imageItem: ClipboardItem?
        for (name, spec) in specs {
            let item = try makeEncryptedItem(spec, in: context, encryption: encryption)
            if spec.type == .image { imageItem = item }
            builtCases.append(MenuCase(name: name, item: item, actions: actions))
        }
        let multiSelection = try (0..<25).map { idx in
            try makeEncryptedItem(
                EncryptedItemSpec(
                    type: .text, preview: "Selected clip \(idx)", payload: Data("Selected clip \(idx)".utf8),
                    mimeType: "public.utf8-plain-text", seq: Int64(100 + idx)
                ),
                in: context, encryption: encryption
            )
        }
        try context.save()
        let multiActions = Self.productionMenuActions(container: container, multiTargets: multiSelection)
        builtCases.append(
            MenuCase(name: "multi_25clips", item: multiSelection[0], actions: multiActions)
        )
        return try MenuFixtureSet(cases: builtCases, imageItem: XCTUnwrap(imageItem), pngBytes: pngNoisy.count)
    }

    static func productionMenuActions(
        container: ModelContainer,
        multiTargets: [ClipboardItem] = []
    )
    -> CardActions {
        var actions = CardActions()
        actions.paste = { _ in }
        actions.pasteAs = { _, _ in }
        actions.pasteSplit = { _, _ in }
        actions.pasteAsFile = { _ in }
        actions.copy = { _ in }
        actions.copyTransformed = { _, _ in }
        actions.copyAsFile = { _ in }
        actions.copyText = { _, _ in }
        actions.copyImage = { _, _ in }
        actions.copyImageData = { _, _ in }
        actions.copyRecognizedText = { _ in true }
        actions.recognizedTextOffered = { RecognizedText.isOffered(for: $0) }
        actions.structuredTransforms = { StructuredPaste.offered(for: $0) }
        actions.barcodeContainer = container
        actions.allowsLiveMenuContent = { !$0.isDeleted }
        actions.decodeJWT = { _ in nil }
        actions.barcodesAllowed = { !$0.isNSFW && $0.sensitivityRaw == nil && !$0.analysisPending }
        actions.imageBytesForBarcodes = { item in
            guard item.sensitivityRaw == nil, !item.isNSFW, !item.analysisPending else { return nil }
            return item.blob?.decryptedData()
        }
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
        if !multiTargets.isEmpty {
            actions.menuTargets = { _ in multiTargets }
            actions.pasteAll = {}
            actions.pasteOneByOne = {}
            actions.sensitivityPlan = { _ in
                ShelfBulk.sensitivityPlan(
                    multiTargets.map {
                        ShelfBulk.SensitivityCandidate(
                            id: $0.id, type: $0.type, isNSFW: $0.isNSFW,
                            isHiddenSecret: $0.sensitivityRaw != nil, isCovered: false, isConcealed: false
                        )
                    },
                    platform: .mac
                )
            }
            actions.canTreatAsSecret = { _ in true }
        }
        return actions
    }

    static func makeSynthetic1080pPNG() throws -> Data {
        let width = 1920
        let height = 1080
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: width * 4,
            bitsPerPixel: 32
        ))
        if let buf = rep.bitmapData {
            var state: UInt64 = 0x5045_5354_4F5F_344B
            let count = width * height * 4
            for idx in stride(from: 0, to: count, by: 4) {
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                buf[idx] = UInt8((state >> 56) & 0xFF)
                buf[idx + 1] = UInt8((state >> 48) & 0xFF)
                buf[idx + 2] = UInt8((state >> 40) & 0xFF)
                buf[idx + 3] = 255
            }
        }
        return rep.representation(using: .png, properties: [:]) ?? Data()
    }

    static func makeLargeJSON(targetBytes: Int) -> String {
        var chunks: [String] = []
        var size = 0
        var idx = 0
        while size < targetBytes {
            let entry = "{\"id\":\(idx),\"service\":\"pesto-sync-\(idx % 12)\","
                + "\"region\":\"eu-central-1\",\"latencyMs\":\(12 + idx % 90),"
                + "\"ok\":true,\"tags\":[\"mac\",\"ios\",\"bench-\(idx % 7)\"]}"
            chunks.append(entry)
            size += entry.utf8.count + 1
            idx += 1
        }
        return "{\"items\":[\(chunks.joined(separator: ","))]}"
    }

    static func makeLargeHTML(targetBytes: Int) -> String {
        var body = "<!doctype html><html><body><h1>Release Report</h1><table>"
        var idx = 0
        while body.utf8.count < targetBytes {
            body += "<tr><td>Item \(idx)</td><td><strong>\(idx * 3)</strong></td>"
                + "<td><a href=\"https://copypesto.net/docs/\(idx)\">Link \(idx)</a></td></tr>"
            idx += 1
        }
        body += "</table></body></html>"
        return body
    }

    struct QuickInsertStormMetrics {
        let buildMs: Double
        let warmBuildMs: Double
        let fileBytes: Int
        let buildPeakMB: Double
        let readStats: LatencyStats
        let readPeakMB: Double
    }

    struct WidgetStormMetrics {
        let buildMs: Double
        let fileBytes: Int
        let decodeStats: LatencyStats
        let peakMB: Double
    }

    private struct QuickInsertRun {
        let metrics: QuickInsertStormMetrics
        let cache: QuickInsertSelection.CleanTextCache
        let options: QuickInsertSelection.Options
    }

    private func measureQuickInsertAndAutoFill(
        in container: ModelContainer,
        recognizedTexts: RecognizedTextStore,
        root: URL,
        key: SymmetricKey,
        icons: [String: Data]
    ) throws
    -> QuickInsertRun {
        let clock = ContinuousClock()
        var buildMs = 0.0
        var writeBytes = 0
        let qiFile = QuickInsertFile(root: root)
        let sharedCache = QuickInsertSelection.CleanTextCache()
        let options = QuickInsertSelection.Options(
            collectionMode: .all, lockedCollectionIDs: LockedCollections.current(),
            keyboardEnabled: true, autoFillEnabled: true
        )
        PreviewTextCache.shared.clear()
        let buildPeak = try measureFootprintGrowth {
            let start = clock.now
            let rawSet = try QuickInsertSelection.set(
                in: container, now: .now, options: options,
                recognizedTexts: recognizedTexts,
                source: { _ in (name: nil, isThisDevice: true) },
                sourceApp: { $0.sourceAppLook },
                cleanTextCache: sharedCache
            ).attachingAppIcons { icons[$0] }
            try qiFile.write(rawSet, with: key)
            buildMs = Self.ms(clock.now - start)
            writeBytes = (try? FileManager.default.attributesOfItem(atPath: qiFile.url.path)[.size] as? Int) ?? 0
        }
        var readSamples: [Double] = []
        let readPeak = try measureFootprintGrowth {
            for _ in 0..<5 {
                let start = clock.now
                XCTAssertNotNil(try qiFile.read(with: key))
                readSamples.append(Self.ms(clock.now - start))
            }
        }
        let metrics = QuickInsertStormMetrics(
            buildMs: buildMs, warmBuildMs: 0, fileBytes: writeBytes,
            buildPeakMB: Double(buildPeak) / 1_048_576.0,
            readStats: Self.stats(readSamples), readPeakMB: Double(readPeak) / 1_048_576.0
        )
        return QuickInsertRun(metrics: metrics, cache: sharedCache, options: options)
    }

    private func measureWidgetSnapshot(
        in container: ModelContainer,
        recognizedTexts: RecognizedTextStore,
        root: URL,
        key: SymmetricKey
    ) throws
    -> WidgetStormMetrics {
        let clock = ContinuousClock()
        var buildMs = 0.0
        var fileBytes = 0
        var decodeSamples: [Double] = []
        let widgetSealed = SealedGroupFile(root: root, format: .widgetSnapshot)
        let peak = try measureFootprintGrowth {
            let start = clock.now
            let snap = try WidgetSnapshotSelection.snapshot(
                in: ModelContext(container), now: .now, theme: .brand,
                recognizedTexts: recognizedTexts,
                lockedCollections: LockedCollections.current(),
                source: { _ in nil }
            )
            try widgetSealed.write(snap, with: key)
            buildMs = Self.ms(clock.now - start)
            fileBytes = (try? FileManager.default.attributesOfItem(atPath: widgetSealed.url.path)[.size] as? Int) ?? 0
            for _ in 0..<5 {
                let dStart = clock.now
                XCTAssertNotNil(try widgetSealed.read(WidgetSnapshot.self, with: key))
                decodeSamples.append(Self.ms(clock.now - dStart))
            }
        }
        return WidgetStormMetrics(
            buildMs: buildMs, fileBytes: fileBytes,
            decodeStats: Self.stats(decodeSamples), peakMB: Double(peak) / 1_048_576.0
        )
    }

    func measureCrossSurfaceWriteStorm(in container: ModelContainer, recognizedTexts: RecognizedTextStore) throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-ext-storm-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let key = SymmetricKey(size: .bits256)
        let icons = Dictionary(uniqueKeysWithValues: RealisticSeed.sourceApps.map { ($0.bundleID, $0.iconData) })
        let writesBefore = Self.logicalWriteBytes()
        let qiRun = try measureQuickInsertAndAutoFill(
            in: container, recognizedTexts: recognizedTexts, root: tempRoot, key: key, icons: icons
        )
        let wdMetrics = try measureWidgetSnapshot(
            in: container, recognizedTexts: recognizedTexts, root: tempRoot, key: key
        )
        let writesAfter = Self.logicalWriteBytes()
        let logicalDeltaKB = Double(writesAfter >= writesBefore ? writesAfter - writesBefore : 0) / 1024.0

        // Measure warm QuickInsert rebuild after logical_writes so the single-storm write total is not double-counted,
        // and under the same footprint-sampler harness as cold so wall times remain directly comparable.
        let clock = ContinuousClock()
        let qiFile = QuickInsertFile(root: tempRoot)
        var warmBuildMs = 0.0
        _ = try measureFootprintGrowth {
            let warmStart = clock.now
            let warmSet = try QuickInsertSelection.set(
                in: container, now: .now, options: qiRun.options,
                recognizedTexts: recognizedTexts,
                source: { _ in (name: nil, isThisDevice: true) },
                sourceApp: { $0.sourceAppLook },
                cleanTextCache: qiRun.cache
            ).attachingAppIcons { icons[$0] }
            try qiFile.write(warmSet, with: key)
            warmBuildMs = Self.ms(clock.now - warmStart)
        }
        let qiMetrics = qiRun.metrics
        let fmt = "cross_surface_storm logical_writes=%.1fKB | "
            + "quickinsert cold=%.1fms warm=%.1fms size=%dKB peak=+%.1fMB | "
            + "autofill_sync_read p50=%.2fms p95=%.2fms max=%.2fms peak=+%.1fMB | "
            + "widget build=%.1fms size=%dKB decode_p50=%.2fms decode_max=%.2fms peak=+%.1fMB"
        emit(
            String(
                format: fmt, logicalDeltaKB,
                qiMetrics.buildMs, warmBuildMs, qiMetrics.fileBytes / 1024, qiMetrics.buildPeakMB,
                qiMetrics.readStats.p50, qiMetrics.readStats.p95, qiMetrics.readStats.max, qiMetrics.readPeakMB,
                wdMetrics.buildMs, wdMetrics.fileBytes / 1024,
                wdMetrics.decodeStats.p50, wdMetrics.decodeStats.max, wdMetrics.peakMB
            )
        )
    }
}
