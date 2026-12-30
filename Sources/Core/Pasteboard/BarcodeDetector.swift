// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO
import os
import Synchronization
import Vision

/// On-device QR and barcode detection for image clips using Apple Vision.
/// Runs locally with no network access and caches results per clip ID/hash in memory only while the app runs.
public enum BarcodeDetector {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "Barcode")
    private static let queue = DispatchQueue(label: "\(AppIdentity.logSubsystem).barcode", qos: .utility)

    fileprivate struct CacheKey: Hashable {
        let id: UUID
        let contentHash: String
    }

    fileprivate struct CacheState {
        var entries: [CacheKey: [BarcodePayload]] = [:]
        var generations = InvalidationGenerations()
    }

    /// The app has one, `.shared`. A parallel test binds `$taskScope`, so another suite's `clearCache()` cannot empty
    /// what it has just stored.
    final class CacheScope: Sendable {
        static let shared = CacheScope()

        fileprivate let state = Mutex(CacheState())
    }

    @TaskLocal static var taskScope: CacheScope?

    private static var cache: CacheScope {
        taskScope ?? .shared
    }

    private static let supportedSymbologies: [VNBarcodeSymbology] = [
        .qr,
        .microQR,
        .aztec,
        .pdf417,
        .dataMatrix,
        .ean13,
        .ean8,
        .upce,
        .code128,
        .code39,
        .code93,
        .i2of5,
        .codabar,
        .gs1DataBar
    ]

    public static func detect(in imageData: Data) async -> [BarcodePayload] {
        guard !OCRService.isDisabled(environment: ProcessInfo.processInfo.environment),
              !Task.isCancelled,
              let boundedPNG = await MediaDecoding.current.boundedPNG(from: imageData, maxPixel: 0),
              !Task.isCancelled else
        {
            return []
        }
        return await detectInBoundedPNG(boundedPNG)
    }

    static func detectInBoundedPNG(_ boundedPNG: Data) async -> [BarcodePayload] {
        guard !OCRService.isDisabled(environment: ProcessInfo.processInfo.environment),
              !Task.isCancelled else { return [] }
        return await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: detectSync(in: boundedPNG))
            }
        }
    }

    public static func cached(id: UUID, contentHash: String) -> [BarcodePayload]? {
        cache.state.withLock { $0.entries[CacheKey(id: id, contentHash: contentHash)] }
    }

    public static func detect(
        id: UUID,
        contentHash: String,
        imageData: @Sendable () -> Data?
    ) async
    -> [BarcodePayload] {
        let key = CacheKey(id: id, contentHash: contentHash)
        let (hit, startVersion) = cache.state.withLock { state in
            (state.entries[key], state.generations.token(for: id))
        }
        if let hit { return hit }
        guard let data = imageData() else { return [] }
        let detected = await detect(in: data)
        guard !Task.isCancelled else { return [] }
        storeIfCurrent(detected, key: key, id: id, startVersion: startVersion)
        return detected
    }

    /// Scans an already-decoded bounded PNG (e.g. shared with OCR during ingest) without a second XPC decode.
    public static func detect(
        id: UUID,
        contentHash: String,
        boundedPNG: Data
    ) async
    -> [BarcodePayload] {
        let key = CacheKey(id: id, contentHash: contentHash)
        let (hit, startVersion) = cache.state.withLock { state in
            (state.entries[key], state.generations.token(for: id))
        }
        if let hit { return hit }
        let detected = await detectInBoundedPNG(boundedPNG)
        guard !Task.isCancelled else { return [] }
        storeIfCurrent(detected, key: key, id: id, startVersion: startVersion)
        return detected
    }

    private static func storeIfCurrent(
        _ detected: [BarcodePayload], key: CacheKey, id: UUID, startVersion: InvalidationGenerations.Token
    ) {
        cache.state.withLock { state in
            guard state.generations.token(for: id) == startVersion else { return }
            if state.entries.count > 128 { state.entries.removeAll() }
            state.entries[key] = detected
        }
    }

    public static func detectSync(in imageData: Data) -> [BarcodePayload] {
        guard !OCRService.isDisabled(environment: ProcessInfo.processInfo.environment),
              let source = CGImageSourceCreateWithData(
                  imageData as CFData,
                  [kCGImageSourceShouldCache: false] as CFDictionary
              ),
              let cgImage = ImageDownsampler.boundedImage(from: source) else
        {
            return []
        }

        let request = VNDetectBarcodesRequest()
        request.symbologies = supportedSymbologies

        do {
            try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        } catch {
            logger.error("Barcode detection failed: \(error.localizedDescription, privacy: .public)")
            return []
        }

        var seen = Set<String>()
        var results: [BarcodePayload] = []
        for observation in request.results ?? [] {
            guard let raw = observation.payloadStringValue else { continue }
            let kind = Self.kind(for: observation.symbology)
            guard let payload = BarcodePayload(rawValue: raw, kind: kind),
                  seen.insert(payload.rawValue).inserted else { continue }
            results.append(payload)
        }
        return results
    }

    static func currentGenerationToken(for id: UUID) -> InvalidationGenerations.Token {
        cache.state.withLock { $0.generations.token(for: id) }
    }

    static func storeCached(
        _ detected: [BarcodePayload],
        id: UUID,
        contentHash: String,
        ifUnchangedSince startVersion: InvalidationGenerations.Token
    ) {
        let key = CacheKey(id: id, contentHash: contentHash)
        storeIfCurrent(detected, key: key, id: id, startVersion: startVersion)
    }

    public static func invalidate(id: UUID) {
        cache.state.withLock { state in
            state.generations.invalidate(id: id)
            state.entries = state.entries.filter { $0.key.id != id }
        }
    }

    public static func clearCache() {
        cache.state.withLock { state in
            state.generations.invalidateAll()
            state.entries.removeAll()
        }
    }

    private static func kind(for symbology: VNBarcodeSymbology) -> BarcodePayload.Kind {
        switch symbology {
        case .qr, .microQR: .qr
        case .aztec: .aztec
        case .pdf417, .microPDF417: .pdf417
        case .dataMatrix: .dataMatrix
        default: .barcode
        }
    }
}
