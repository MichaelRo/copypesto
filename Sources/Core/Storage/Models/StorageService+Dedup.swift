// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import UniformTypeIdentifiers

extension StorageService {
    /// The clips that hold this content, the one used most recently first (ADR 0016): an edit can give two clips one
    /// text, and a fresh copy of it moves only that one.
    static func holding(_ forms: [String]) -> FetchDescriptor<ClipboardItem> {
        FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { forms.contains($0.contentHash) },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse), SortDescriptor(\.sequenceNumber, order: .reverse)]
        )
    }

    /// When this content is already in the history, moves that clip to the front (and records where it was copied
    /// from) instead of storing a second one. True when it did.
    func popExistingDuplicate(
        matching descriptor: FetchDescriptor<ClipboardItem>,
        hash: String,
        now: Date,
        bundleID: String?,
        isRemote: Bool? = nil,
        onlyAdvanceTimestamp: Bool = false,
        collectionID: UUID? = nil,
        assignCollectionOnlyIfUnfiled: Bool = false,
        recordsLocalCapture: Bool = true,
        wipeGeneration: UInt64? = nil
    ) async throws
    -> Bool {
        guard let matchedID = try modelContext.fetch(descriptor).first?.id else { return false }
        let appRecord = await resolveDuplicateSource(isRemote: isRemote, bundleID: bundleID)
        if let wipeGeneration { try checkHistoryWipe(wipeGeneration) }
        var byID = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == matchedID })
        byID.fetchLimit = 1
        guard let existing = try modelContext.fetch(byID).first, !existing.isDeleted else { return false }
        existing.contentHash = hash // upgrades an item stored under the old plain hash
        if !onlyAdvanceTimestamp || now > existing.timestamp {
            existing.moveForward(
                to: now, copiedHere: recordsLocalCapture && !onlyAdvanceTimestamp && isRemote != true
            )
        }
        if let collectionID, try !assignCollectionOnlyIfUnfiled || isUnfiled(existing.collectionID) {
            if existing.collectionID != collectionID {
                existing.collectionID = collectionID
                existing.collectionOrder = nil
            }
        }
        if recordsLocalCapture {
            lastIngestedHash = (hash, now)
            lastInsertedClip = nil
        }
        applyDuplicateSource(existing, isRemote: isRemote, bundleID: bundleID, appRecord: appRecord)
        try saveOrRollback()
        return true
    }

    func resolveDuplicateSource(isRemote: Bool?, bundleID: String?) async -> SourceAppRecord? {
        guard let bundleID, isRemote != true else { return nil }
        return await resolver.resolve(bundleID: bundleID)
    }

    func applyDuplicateSource(
        _ item: ClipboardItem,
        isRemote: Bool?,
        bundleID: String?,
        appRecord: SourceAppRecord?
    ) {
        if let isRemote {
            if !isRemote {
                item.isRemote = false
            } else if item.isRemote {
                item.sourceBundleID = nil
                item.sourceAppName = PasteboardCapture.remoteSourceName
                item.sourceDominantColorHex = nil
            }
        }
        if let bundleID, isRemote != true, let appRecord {
            item.sourceBundleID = bundleID
            item.sourceAppName = appRecord.displayName
            item.sourceDominantColorHex = appRecord.dominantColorHex
        }
    }

    func validatedManualCollectionID(_ id: UUID?) throws -> UUID? {
        guard let id, let board = try pinboard(id: id), !board.isSmart else { return nil }
        return board.id
    }

    func isUnfiled(_ existingID: UUID?) throws -> Bool {
        guard let existingID else { return true }
        return try pinboard(id: existingID) == nil
    }

    private struct PerceptualCandidate {
        let id: UUID
        let blobData: Data
        let pixelWidth: Int?
        let pixelHeight: Int?
    }

    func perceptualDuplicate(
        of candidateHash: String,
        payload: Data,
        fingerprint: PictureFingerprint? = nil,
        pixelWidth: Int? = nil,
        pixelHeight: Int? = nil
    ) async
    -> UUID? {
        let imageTypeRaw = ClipboardType.image.rawValue
        var descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.typeRaw == imageTypeRaw },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = 50
        guard let recent = try? modelContext.fetch(descriptor) else { return nil }
        let dimensionMatched = recent.filter { item in
            if let pixelWidth, let itemWidth = item.pixelWidth, itemWidth != pixelWidth { return false }
            if let pixelHeight, let itemHeight = item.pixelHeight, itemHeight != pixelHeight { return false }
            return true
        }
        let nominatedIDs = Set(PerceptualHasher.nominees(
            for: candidateHash, among: dimensionMatched.map { (id: $0.id, hash: $0.perceptualHash) }
        ))
        // Extract plain value snapshots before any XPC `await` so concurrent deletes cannot invalidate models.
        let candidates: [PerceptualCandidate] = dimensionMatched.compactMap { item in
            guard nominatedIDs.contains(item.id) else { return nil }
            if let fingerprint, let stored = item.metadata.pictureFingerprint, fingerprint.rulesOut(stored) {
                return nil
            }
            guard let existingData = item.blob?.decryptedData() else { return nil }
            return PerceptualCandidate(
                id: item.id, blobData: existingData, pixelWidth: item.pixelWidth, pixelHeight: item.pixelHeight
            )
        }
        guard !candidates.isEmpty else { return nil }
        let isXPC = !MediaDecoding.current.decodesInProcess
        let safePayload = isXPC ? await MediaDecoding.current.boundedPNG(from: payload, maxPixel: 0) : payload
        let digest = safePayload.flatMap { pixelDigest($0) }
        for candidate in candidates {
            let safeExisting = isXPC
                ? await MediaDecoding.current.boundedPNG(from: candidate.blobData, maxPixel: 0)
                : candidate.blobData
            if let digest, let safeExisting, pixelDigest(safeExisting) == digest {
                return candidate.id
            }
            guard let width = candidate.pixelWidth, let height = candidate.pixelHeight,
                  width == pixelWidth, height == pixelHeight,
                  Self.hasLossyEncoding(payload) || Self.hasLossyEncoding(candidate.blobData) else { continue }
            if let safePayload, let safeExisting, Self.isCrossFormatNearMatch(safePayload, safeExisting) {
                return candidate.id
            }
        }
        return nil
    }

    private static func hasLossyEncoding(_ data: Data) -> Bool {
        if data.starts(with: [0xFF, 0xD8, 0xFF]) { return true }
        if data.count >= 12,
           data.starts(with: [0x52, 0x49, 0x46, 0x46]),
           data[8..<12].elementsEqual([0x57, 0x45, 0x42, 0x50])
        {
            return true
        }
        if data.count >= 12, data[4..<8].elementsEqual([0x66, 0x74, 0x79, 0x70]) {
            let brand = String(bytes: data[8..<12], encoding: .ascii)
            return brand == "heic" || brand == "heix" || brand == "mif1" || brand == "msf1" || brand == "hevc"
        }
        return false
    }

    private static func isCrossFormatNearMatch(_ lhs: Data, _ rhs: Data) -> Bool {
        guard let left = normalizedSmallPixels(lhs),
              let right = normalizedSmallPixels(rhs),
              left.count == right.count,
              !left.isEmpty else
        {
            return false
        }
        var maxDiff = 0
        var totalRGBDiff = 0
        var totalAlphaDiff = 0
        let pixelCount = left.count / 4
        guard pixelCount > 0 else { return false }
        for index in left.indices {
            let diff = abs(Int(left[index]) - Int(right[index]))
            if diff > maxDiff { maxDiff = diff }
            if maxDiff > 36 { return false }
            if index % 4 == 3 {
                totalAlphaDiff += diff
            } else {
                totalRGBDiff += diff
            }
        }
        let meanRGBDiff = Double(totalRGBDiff) / Double(pixelCount * 3)
        let meanAlphaDiff = Double(totalAlphaDiff) / Double(pixelCount)
        return meanRGBDiff <= 6.0 && meanAlphaDiff <= 6.0
    }

    private static func normalizedSmallPixels(_ data: Data) -> [UInt8]? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCache: false,
            kCGImageSourceThumbnailMaxPixelSize: 64
        ]
        guard let source = CGImageSourceCreateWithData(
            data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary
        ),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else
        {
            return nil
        }
        let side = 16
        let bytesPerRow = side * 4
        var buffer = [UInt8](repeating: 0, count: side * bytesPerRow)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &buffer,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return buffer
    }

    func storeEmbedding(itemID: UUID, contentHash: String, embeddingData: Data) throws {
        var desc = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.id == itemID && $0.contentHash == contentHash }
        )
        desc.fetchLimit = 1
        // A clip hidden while its vector was computed (Treat as Secret, ADR 0003) keeps none.
        guard let item = try modelContext.fetch(desc).first, item.sensitivityRaw == nil else { return }
        item.embeddingData = embeddingData
        try saveOrRollback()
    }
}
