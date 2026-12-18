// SPDX-License-Identifier: MIT
import Foundation
import os
import SwiftData

extension StorageService {
    /// Largest GIF kept in place of a still picture (the same bound a link preview uses).
    static let largestUpgradedGIFBytes = 16 * 1024 * 1024

    /// Starts the fetch for a clip saved from a still picture and the address of its GIF, once the still's verdict is
    /// in (ADR 0006). With `screens`, the still passed and the GIF is screened before it replaces it: a GIF the model
    /// flags is still kept, so Show plays it, and the clip is flagged. Tracked, so `waitForBackgroundWork()` waits for
    /// it.
    func startGIFUpgrade(of itemID: UUID, from address: URL, screens: Bool) {
        guard let fetcher = remoteGIFFetcher else { return }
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
            await endAnalysis(taskID, for: itemID)
        }
        trackBackgroundTask(taskID, for: itemID, in: &pendingAnalyses, task: task)
    }

    /// Stores the GIF as the clip's data, so the card plays it and a paste carries it. Anything that is not a GIF, or
    /// is
    /// too large, or arrives for a clip that has gone, changes nothing.
    func upgrade(_ itemID: UUID, toGIF fetched: Data, flagging flagged: Bool = false) async {
        guard fetched.count <= Self.largestUpgradedGIFBytes else { return }
        let data: Data
        if fetched.isGIF {
            data = fetched
        } else if let converted = await MediaDecoding.current.animatedGIF(from: fetched, maxPixel: 600, maxFrames: 60) {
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
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID })
        descriptor.fetchLimit = 1
        guard let item = try? modelContext.fetch(descriptor).first else { return }
        do {
            guard try await replaceStillWithGIF(item, data: data) else { return }
            if flagged { item.isNSFW = true }
            SyncJournal.stampPayloadChange(item, in: modelContext)
            ThumbnailService.invalidate(id: itemID)
            BarcodeDetector.invalidate(id: itemID)
            try saveOrRollback()
        } catch {
            Self.analysisLogger.error("GIF not stored: \(error.localizedDescription, privacy: .public)")
        }
    }

    func replaceStillWithGIF(_ item: ClipboardItem, data: Data) async throws -> Bool {
        guard item.type == .image, let blob = item.blob, blob.mimeType != "com.compuserve.gif",
              data.isGIF, data.count <= Self.largestUpgradedGIFBytes else { return false }
        let signals = await MediaDecoding.current.pictureSignals(from: data)
        let dimensions = await MediaDecoding.current.pixelDimensions(of: data)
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
        }
        if let dimensions {
            item.pixelWidth = dimensions.width
            item.pixelHeight = dimensions.height
        }
        return true
    }
}
