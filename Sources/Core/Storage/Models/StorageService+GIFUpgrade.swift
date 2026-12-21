// SPDX-License-Identifier: MIT
import Foundation
import os
import SwiftData

extension StorageService {
    // Largest GIF kept in place of a still picture (matches `URLMetadataFetcher.maxDownloadBytes` per platform).
    #if os(macOS)
    static let largestUpgradedGIFBytes = 32 * 1024 * 1024
    #else
    static let largestUpgradedGIFBytes = 16 * 1024 * 1024
    #endif

    /// Saves a deferred GIF source address locally on a flagged still so an explicit Show can fetch and animate it.
    func storePendingGIFSource(_ address: URL, for itemID: UUID) {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID })
        descriptor.fetchLimit = 1
        guard let item = try? modelContext.fetch(descriptor).first,
              item.type == .image, item.blob?.mimeType != "com.compuserve.gif" else { return }
        item.updateMetadata { $0.pendingGIFSourceURL = address.absoluteString }
        try? saveOrRollback()
    }

    /// Fetches a deferred GIF on demand when the person explicitly clicks Show on a blurred still clip (ADR 0006).
    /// Respects strict skip-sensitive-media, Link Previews, lock state, and host guards via `remoteGIFFetcher`.
    public func upgradePendingGIFIfNeeded(id itemID: UUID) async {
        guard !skipSensitiveMedia(), !inFlightGIFUpgrades.contains(itemID) else { return }
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID })
        descriptor.fetchLimit = 1
        guard let item = try? modelContext.fetch(descriptor).first,
              item.type == .image,
              item.sensitivityRaw == nil,
              item.blob?.mimeType != "com.compuserve.gif",
              let raw = item.metadata.pendingGIFSourceURL,
              let address = URL(string: raw) else { return }
        startGIFUpgrade(of: itemID, from: address, screens: false)
    }

    /// Starts the fetch for a clip saved from a still picture and the address of its GIF, once the still's verdict is
    /// in (ADR 0006). With `screens`, the still passed and the GIF is screened before it replaces it: a GIF the model
    /// flags is still kept, so Show plays it, and the clip is flagged. Tracked, so `waitForBackgroundWork()` waits for
    /// it.
    func startGIFUpgrade(of itemID: UUID, from address: URL, screens: Bool) {
        guard let fetcher = remoteGIFFetcher, inFlightGIFUpgrades.insert(itemID).inserted else { return }
        let screener = imageScreener
        let taskID = UUID()
        let task = Task.detached(priority: .utility) { [self] in
            let fetching = PerfSignposts.copy.begin("gifUpgrade")
            if !Task.isCancelled, let data = await fetcher(address), !Task.isCancelled {
                let flagged = screens ? await screener.isSensitive(imageData: data) : false
                if !Task.isCancelled {
                    await upgrade(itemID, toGIF: data, flagging: flagged)
                }
            }
            fetching.end()
            await finishGIFUpgrade(itemID, taskID: taskID)
        }
        trackBackgroundTask(taskID, for: itemID, in: &pendingAnalyses, task: task)
    }

    private func finishGIFUpgrade(_ itemID: UUID, taskID: UUID) {
        inFlightGIFUpgrades.remove(itemID)
        endAnalysis(taskID, for: itemID)
    }

    /// Stores the GIF as the clip's data, so the card plays it and a paste carries it. Anything that is not a GIF, or
    /// is
    /// too large, or arrives for a clip that has gone, changes nothing.
    func upgrade(_ itemID: UUID, toGIF fetched: Data, flagging flagged: Bool = false) async {
        guard fetched.count <= Self.largestUpgradedGIFBytes else { return }
        let data: Data
        if fetched.isGIF {
            data = fetched
        } else if let converted = await MediaDecoding.current.boundedAnimatedGIF(
            from: fetched, maxBytes: Self.largestUpgradedGIFBytes
        ) {
            data = converted
        } else {
            return
        }
        if skipSensitiveMedia() {
            guard !flagged else { return }
            do {
                try await verifyPicture(data)
            } catch {
                Self.analysisLogger.debug("GIF upgrade skipped by strict screening")
                return
            }
        }
        let generation = historyWipeGeneration
        let signals = await MediaDecoding.current.pictureSignals(from: data)
        let dimensions = await MediaDecoding.current.pixelDimensions(of: data)
        guard !Task.isCancelled, (try? checkHistoryWipe(generation)) != nil else { return }

        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID })
        descriptor.fetchLimit = 1
        guard let item = try? modelContext.fetch(descriptor).first, !item.isDeleted else { return }
        do {
            guard try replaceStillWithGIF(item, data: data, signals: signals, dimensions: dimensions) else { return }
            if flagged { item.isNSFW = true }
            SyncJournal.stampPayloadChange(item, in: modelContext)
            ThumbnailService.invalidate(id: itemID)
            BarcodeDetector.invalidate(id: itemID)
            try saveOrRollback()
        } catch {
            Self.analysisLogger.error("GIF not stored: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func canReplaceStill(_ item: ClipboardItem, with data: Data) -> Bool {
        item.type == .image && item.blob?.mimeType != "com.compuserve.gif"
            && data.isGIF && data.count <= largestUpgradedGIFBytes
    }

    func replaceStillWithGIF(
        _ item: ClipboardItem,
        data: Data,
        signals: PictureSignals?,
        dimensions: (width: Int, height: Int)?
    ) throws
    -> Bool {
        guard Self.canReplaceStill(item, with: data), let blob = item.blob else { return false }
        let envelope = try encryption.encrypt(
            data, associatedData: BlobEncryption.associatedData(itemID: item.id, field: .blob)
        )
        blob.encryptedData = envelope.ciphertext
        blob.nonceData = envelope.nonce
        blob.mimeType = "com.compuserve.gif"
        blob.aadBound = true
        item.byteSize = data.count
        item.updateMetadata {
            $0.pictureFingerprint = nil
            $0.pictureSignals = signals
            $0.pendingGIFSourceURL = nil
        }
        if let dimensions {
            item.pixelWidth = dimensions.width
            item.pixelHeight = dimensions.height
        }
        return true
    }
}
