// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

/// Verified non-secret text and negative verdicts carried across rebuilds so an unchanged clip is neither decrypted nor
/// secret-scanned again (ADR 0022, P0-7). Eligibility (sensitivity, lock, expiry, collection) is always checked fresh
/// before any lookup, and every entry is purged on History Lock and Clear History.
public final class QuickInsertCleanTextCache: Sendable {
    public enum TextVerdict: Sendable, Equatable {
        case clean(String)
        case rejected
    }

    public struct ImageVerdict: Sendable, Equatable {
        public let isClean: Bool
        public let ocrText: String?
        public let thumbnailRevision: String?
        public let isAnimated: Bool?
    }

    private struct CachedText {
        let contentHash: String
        let byteSize: Int
        let textLength: Int
        let verdict: TextVerdict
    }

    private struct CachedImage {
        let contentHash: String
        let byteSize: Int
        let previewNonce: Data?
        let metadataNonce: Data?
        let previewLength: Int
        let verdict: ImageVerdict
    }

    private struct State {
        var generation: UInt64 = 0
        var texts: [UUID: CachedText] = [:]
        var images: [UUID: CachedImage] = [:]
    }

    private let state = Mutex(State())

    public init() {}

    var currentGeneration: UInt64 {
        state.withLock(\.generation)
    }

    func textVerdict(for item: ClipboardItem) -> TextVerdict? {
        guard !item.contentHash.isEmpty else { return nil }
        return state.withLock { box in
            guard let hit = box.texts[item.id],
                  hit.contentHash == item.contentHash,
                  hit.byteSize == item.byteSize,
                  hit.textLength == item.textLength else { return nil }
            return hit.verdict
        }
    }

    func verifiedText(for item: ClipboardItem) -> String? {
        guard case let .clean(text) = textVerdict(for: item) else { return nil }
        return text
    }

    func store(_ text: String, for item: ClipboardItem, expectedGeneration: UInt64? = nil) {
        storeVerdict(.clean(text), for: item, expectedGeneration: expectedGeneration)
    }

    func storeRejected(for item: ClipboardItem, expectedGeneration: UInt64? = nil) {
        storeVerdict(.rejected, for: item, expectedGeneration: expectedGeneration)
    }

    func storePrewarmed(
        _ verdict: TextVerdict,
        id: UUID,
        contentHash: String,
        byteSize: Int,
        textLength: Int,
        expectedGeneration: UInt64? = nil
    ) {
        guard !contentHash.isEmpty else { return }
        state.withLock { box in
            if let expectedGeneration, box.generation != expectedGeneration { return }
            box.texts[id] = CachedText(
                contentHash: contentHash,
                byteSize: byteSize,
                textLength: textLength,
                verdict: verdict
            )
        }
    }

    private func storeVerdict(_ verdict: TextVerdict, for item: ClipboardItem, expectedGeneration: UInt64?) {
        storePrewarmed(
            verdict,
            id: item.id,
            contentHash: item.contentHash,
            byteSize: item.byteSize,
            textLength: item.textLength,
            expectedGeneration: expectedGeneration
        )
    }

    func verifiedImage(for item: ClipboardItem, previewLength: Int) -> ImageVerdict? {
        guard !item.contentHash.isEmpty else { return nil }
        return state.withLock { box in
            guard let hit = box.images[item.id],
                  hit.contentHash == item.contentHash,
                  hit.byteSize == item.byteSize,
                  hit.previewNonce == item.previewNonce,
                  hit.metadataNonce == item.metadataNonce,
                  hit.previewLength == previewLength else { return nil }
            return hit.verdict
        }
    }

    func storeImage(
        verdict: ImageVerdict,
        previewLength: Int,
        for item: ClipboardItem,
        expectedGeneration: UInt64? = nil
    ) {
        guard !item.contentHash.isEmpty else { return }
        // Avoid caching a clean nil OCR when the preview is full-length: `finishAnalysis` commits the preview before
        // writing the full recognized-text file, so a concurrent rebuild must re-check once the file lands.
        if verdict.isClean, verdict.ocrText == nil, previewLength >= CardPreviewText.previewLength { return }
        state.withLock { box in
            if let expectedGeneration, box.generation != expectedGeneration { return }
            box.images[item.id] = CachedImage(
                contentHash: item.contentHash,
                byteSize: item.byteSize,
                previewNonce: item.previewNonce,
                metadataNonce: item.metadataNonce,
                previewLength: previewLength,
                verdict: verdict
            )
        }
    }

    func retain(
        only ids: Set<UUID>,
        keepingImages imageIDs: Set<UUID> = [],
        keepingInspected inspected: Set<UUID> = [],
        expectedGeneration: UInt64? = nil
    ) {
        let keptText = ids.union(inspected)
        state.withLock { box in
            if let expectedGeneration, box.generation != expectedGeneration { return }
            box.texts = box.texts.filter { keptText.contains($0.key) }
            box.images = box.images.filter { ids.contains($0.key) || imageIDs.contains($0.key) }
        }
    }

    public var isEmpty: Bool {
        state.withLock { $0.texts.isEmpty && $0.images.isEmpty }
    }

    public func removeAll() {
        state.withLock { box in
            box.generation &+= 1
            box.texts.removeAll()
            box.images.removeAll()
        }
    }
}
