// SPDX-License-Identifier: MIT
#if DEBUG || PESTO_TEST_HOOKS
import CryptoKit
import Foundation
import SwiftData
import UniformTypeIdentifiers

public extension RealisticSeed {
    /// Installs the complete realistic cross-platform benchmark library using batched `StorageService` inserts
    /// (50× fewer SQLite commits) while preserving real AES-GCM encryption, preview sealing, metadata sealing,
    /// link preview image sidecars, OCR recognized-text sidecars, collections, smart rules, and locked vault state.
    @MainActor
    static func install(
        container: ModelContainer,
        service: StorageService,
        count: Int,
        showsRemoteOrigin: Bool,
        fileRoot: URL = AppPaths.supportDirectory.appendingPathComponent("seed-files", isDirectory: true),
        now: Date = .now
    ) async throws
    -> Int {
        let context = ModelContext(container)
        try installCollections(in: context)
        let files = try prepareLocalFileFixtures(in: fileRoot)
        let entries = entries(count: count, now: now)
        let existingClips = try Set(context.fetch(FetchDescriptor<ClipboardItem>()).map(\.id))

        let pending = entries.filter { !existingClips.contains($0.id) }
        if !pending.isEmpty {
            let batchSize = 50
            for start in stride(from: 0, to: pending.count, by: batchSize) {
                let slice = pending[start..<min(start + batchSize, pending.count)]
                let captures = slice.map { entry in
                    (
                        entry: entry,
                        capture: makeCapture(for: entry, files: files, showsRemoteOrigin: showsRemoteOrigin, now: now)
                    )
                }
                try await service.insertRealisticBatch(captures)
            }
        }
        await service.waitForBackgroundWork()
        await service.clearModelContext()

        try await applyPostIngestMetadata(
            entries: entries, container: container, service: service, showsRemoteOrigin: showsRemoteOrigin, now: now
        )
        RealisticSeedArt.clearCache()
        return entries.count
    }

    @MainActor
    private static func installCollections(in context: ModelContext) throws {
        let existingBoards = try Set(context.fetch(FetchDescriptor<Pinboard>()).map(\.id))
        for (order, collection) in collections.enumerated() where !existingBoards.contains(collection.id) {
            let ruleData = collection.smartRuleSet.flatMap { try? SmartCollectionPredicate.encodeRuleSet($0) }
            context.insert(Pinboard(
                id: collection.id,
                name: collection.name,
                symbolName: collection.symbol,
                colorHex: collection.colorHex,
                sortOrder: order,
                isSmart: collection.isSmart,
                smartPredicateData: ruleData,
                schemaVersion: collection.isSmart ? 2 : 1,
                triggerBundleID: collection.triggerBundleID
            ))
            if collection.isLocked {
                LockedCollections.lock(collection.id)
            }
        }
        try context.saveOrRollback()
    }

    private struct LocalFiles {
        let root: URL
        let pdf: URL
        let swift: URL
        let json: URL
        let doc: URL
        let sheet: URL
        let deck: URL
        let figma: URL
        let png: URL
        let video: URL
        let audio: URL
        let archive: URL
        let makefile: URL
        let gif: URL
        let folder: URL
    }

    private static func prepareLocalFileFixtures(in root: URL) throws -> LocalFiles {
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        func write(_ name: String, data: Data) throws -> URL {
            let url = root.appendingPathComponent(name)
            if !fm.fileExists(atPath: url.path) { try data.write(to: url, options: .atomic) }
            return url
        }
        let folder = root.appendingPathComponent("Projects-2026", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return try LocalFiles(
            root: root,
            pdf: write("Q4-Invoice-2026.pdf", data: Data("%PDF-1.4\n%Pesto fixture\n".utf8)),
            swift: write("LibraryGrid.swift", data: Data("// Pesto fixture\nstruct Bench {}\n".utf8)),
            json: write("package.json", data: Data("{\"name\":\"pesto\",\"version\":\"1.14.0\"}\n".utf8)),
            doc: write("Product-Spec.docx", data: Data("Pesto Product Spec Fixture".utf8)),
            sheet: write("Q4-Budget.xlsx", data: Data("Metric,Value\nFPS,120\n".utf8)),
            deck: write("Launch-Deck.key", data: Data("Pesto Launch Deck".utf8)),
            figma: write("Pesto-Cards.fig", data: Data("Pesto Figma Kit".utf8)),
            png: write("diagram.png", data: RealisticSeedArt.pngData(for: .photo4x3, seed: 1)),
            video: write("LaunchDemo.mp4", data: Data("ftypisom".utf8)),
            audio: write("voice-memo.m4a", data: Data("ftypM4A ".utf8)),
            archive: write("Pesto-1.14.1.dmg", data: Data("Pesto archive".utf8)),
            makefile: write("Makefile", data: Data("all:\n\t@echo pesto\n".utf8)),
            gif: write("pesto-dance.gif", data: RealisticSeedArt.gifData(variant: 0, seed: 999)),
            folder: folder
        )
    }

    // swiftlint:disable:next cyclomatic_complexity
    private static func urls(for spec: FileSpec, files: LocalFiles) -> [URL] {
        switch spec {
        case .localPDF: [files.pdf]
        case .localCode: [files.swift]
        case .localBracesCode: [files.json]
        case .localDocument: [files.doc]
        case .localSpreadsheet: [files.sheet]
        case .localPresentation: [files.deck]
        case .localVectorDesign: [files.figma]
        case .localRasterDesign: [files.png]
        case .localVideo: [files.video]
        case .localAudio: [files.audio]
        case .localArchive: [files.archive]
        case .localGeneric: [files.makefile]
        case .localAnimatedGIF: [files.gif]
        case .localFolder: [files.folder]
        case let .stack(count, _):
            (0..<count).map {
                [files.pdf, files.png, files.json, files.archive, files.swift, files.sheet][$0 % 6]
            }
        case let .missingLocal(index):
            [URL(fileURLWithPath: "/Users/pesto-fixture/Documents/moved-archive-\(index).pdf")]
        case let .remoteMac(index):
            [URL(fileURLWithPath: "/Users/maya/Desktop/Design-System-\(index).fig")]
        }
    }

    private static func makeCapture(
        for entry: Entry,
        files: LocalFiles,
        showsRemoteOrigin: Bool,
        now: Date
    )
    -> PasteboardCapture {
        let isRemote = entry.isUniversalClipboard && showsRemoteOrigin
        switch entry.payload {
        case let .text(string):
            let data = Data(string.utf8)
            var capture = PasteboardCapture(
                typeIdentifier: UTType.utf8PlainText.identifier,
                payload: data,
                payloadString: string,
                frontmostBundleID: entry.appBundleID,
                timestamp: entry.timestamp,
                contentHash: sha256Hex(data),
                isRemote: isRemote,
                isConcealed: entry.isConcealedCopy,
                concealedUntil: entry.isConcealedCopy ? now.addingTimeInterval(7200) : nil,
                concealedSourceBundleID: entry.isConcealedCopy ? entry.appBundleID : nil
            )
            capture.captureMethod = entry.captureMethod
            return capture
        case let .file(spec):
            let encoded = FileClip.encode(urls(for: spec, files: files))
            let data = Data(encoded.utf8)
            var capture = PasteboardCapture(
                typeIdentifier: UTType.fileURL.identifier,
                payload: data,
                payloadString: encoded,
                frontmostBundleID: entry.appBundleID,
                timestamp: entry.timestamp,
                contentHash: sha256Hex(data),
                isRemote: isRemote
            )
            capture.captureMethod = entry.captureMethod
            return capture
        case let .picture(archetype, seed):
            let data = RealisticSeedArt.pngData(for: archetype, seed: seed)
            var capture = PasteboardCapture(
                typeIdentifier: UTType.png.identifier,
                payload: data,
                frontmostBundleID: entry.appBundleID,
                timestamp: entry.timestamp,
                contentHash: sha256Hex(data),
                isRemote: isRemote
            )
            capture.captureMethod = entry.captureMethod
            return capture
        case let .gif(variant, seed):
            let data = RealisticSeedArt.gifData(variant: variant, seed: seed)
            var capture = PasteboardCapture(
                typeIdentifier: UTType.gif.identifier,
                payload: data,
                frontmostBundleID: entry.appBundleID,
                timestamp: entry.timestamp,
                contentHash: sha256Hex(data),
                isRemote: isRemote
            )
            capture.captureMethod = entry.captureMethod
            return capture
        }
    }

    @MainActor
    private static func applyPostIngestMetadata(
        entries: [Entry],
        container: ModelContainer,
        service: StorageService,
        showsRemoteOrigin: Bool,
        now: Date
    ) async throws {
        let context = ModelContext(container)
        let items = try Dictionary(uniqueKeysWithValues: context.fetch(FetchDescriptor<ClipboardItem>()).map {
            ($0.id, $0)
        })
        let appsByBundleID = Dictionary(uniqueKeysWithValues: sourceApps.map { ($0.bundleID, $0) })
        let ogJPEG = RealisticSeedArt.linkPreviewJPEG()
        let ocrStore = service.recognizedTexts

        for entry in entries {
            guard let item = items[entry.id] else { continue }
            applyScalarFields(
                item, entry: entry, app: appsByBundleID[entry.appBundleID],
                showsRemoteOrigin: showsRemoteOrigin, now: now
            )
            try await applySidecarsAndSecrets(
                item, entry: entry, service: service, ocrStore: ocrStore, ogJPEG: ogJPEG
            )
            applyItemMetadata(item, entry: entry)
        }
        try context.saveOrRollback()
    }

    private static func applyScalarFields(
        _ item: ClipboardItem,
        entry: Entry,
        app: SourceAppRecord?,
        showsRemoteOrigin: Bool,
        now: Date
    ) {
        if let app {
            item.sourceBundleID = app.bundleID
            item.sourceAppName = app.displayName
            item.sourceDominantColorHex = app.dominantColorHex
        }
        if let forcedType = entry.forcedType { item.typeRaw = forcedType.rawValue }
        if let forcedLanguage = entry.forcedLanguage { item.detectedLanguage = forcedLanguage }
        if entry.isPinned { item.isPinned = true }
        if let hotkey = entry.pinnedHotkeyIndex { item.pinnedHotkeyIndex = hotkey }
        if entry.pasteCount > 0 { item.pasteCount = entry.pasteCount }
        if let ttl = entry.expiresInSeconds, !entry.isPinned { item.expiresAt = now.addingTimeInterval(ttl) }
        if entry.isNSFW { item.isNSFW = true }
        let isRemoteFile = if case .file(.remoteMac) = entry.payload { true } else { false }
        if (showsRemoteOrigin && entry.isRemoteSync) || isRemoteFile {
            item.syncOrigin = handoffDeviceID
            item.syncArrived = true
        }
    }

    @MainActor
    private static func applySidecarsAndSecrets(
        _ item: ClipboardItem,
        entry: Entry,
        service: StorageService,
        ocrStore: RecognizedTextStore,
        ogJPEG: Data
    ) async throws {
        if let recognized = entry.recognizedText {
            try? ocrStore.save(recognized, for: item.id)
            let previewData = Data(String(recognized.prefix(500)).utf8)
            let envelope = try await service.sealPreviewEnvelope(previewData, itemID: item.id)
            item.previewText = ""
            item.previewCiphertext = envelope.ciphertext
            item.previewNonce = envelope.nonce
            item.previewAADBound = true
        }
        if let secretCategory = entry.forceSecretCategory, item.sensitivityRaw == nil {
            item.sensitivityRaw = secretCategory.rawValue
            let mask = SensitiveContentDetector.dotsOnlyMask
            let envelope = try await service.sealPreviewEnvelope(Data(mask.utf8), itemID: item.id)
            item.previewText = ""
            item.previewCiphertext = envelope.ciphertext
            item.previewNonce = envelope.nonce
            item.previewAADBound = true
        }
        if let link = entry.linkPreview, link.hasImage {
            try? service.linkPreviews.save(ogJPEG, for: item.id)
        }
    }

    private static func applyItemMetadata(_ item: ClipboardItem, entry: Entry) {
        let hasAnything = entry.customTitle != nil || entry.userNote != nil || !entry.tags.isEmpty
            || entry.mark != nil || entry.linkPreview != nil || entry.isAlwaysCovered
            || entry.fieldMemory != nil || entry.pasteCount > 0
        guard hasAnything else { return }
        item.updateMetadata { meta in
            if let title = entry.customTitle { meta.customTitle = title }
            if let note = entry.userNote { meta.userNote = note }
            if !entry.tags.isEmpty { meta.tags = entry.tags }
            if let mark = entry.mark { meta.mark = mark }
            if entry.isAlwaysCovered { meta.alwaysCovered = true }
            if let memory = entry.fieldMemory { meta.fieldMemory = memory }
            if let link = entry.linkPreview {
                meta.ogTitle = link.ogTitle
                meta.ogSiteName = link.ogSiteName
                meta.linkPreviewFetched = true
                meta.linkPreviewVersion = ClipboardItem.currentLinkPreviewVersion
            }
            if entry.pasteCount > 0 {
                meta.pasteDays = [Int(Date.now.timeIntervalSinceReferenceDate / 86_400)]
            }
        }
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

extension StorageService {
    func insertRealisticBatch(
        _ batch: [(entry: RealisticSeed.Entry, capture: PasteboardCapture)]
    ) async throws {
        var finishes: [() -> Void] = []
        finishes.reserveCapacity(batch.count)
        let options = IngestOptions(
            rewritesText: false,
            popsLookalikePicture: false,
            checksLookalikePicture: false,
            bumpsExistingDuplicate: false,
            keepsSameText: true,
            knownNSFW: false,
            screensExplicitLinks: false,
            recordsLocalCapture: false,
            commit: false
        )
        for pair in batch {
            if let inserted = try await insert(
                pair.capture,
                preferredItemID: pair.entry.id,
                collectionID: pair.entry.collectionID,
                options: options
            ) {
                finishes.append(inserted.finish)
            }
        }
        try saveOrRollback()
        for finish in finishes {
            finish()
        }
    }

    func sealPreviewEnvelope(_ data: Data, itemID: UUID) throws -> BlobEncryption.EncryptedEnvelope {
        try sealPreview(data, itemID: itemID)
    }
}
#endif
