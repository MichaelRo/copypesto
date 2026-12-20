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

    private struct CacheKey: Hashable {
        let id: UUID
        let contentHash: String
    }

    private struct CacheState {
        var entries: [CacheKey: [BarcodePayload]] = [:]
        var globalGeneration: UInt64 = 0
        var itemGenerations: [UUID: UInt64] = [:]

        func version(for id: UUID) -> (UInt64, UInt64) {
            (globalGeneration, itemGenerations[id] ?? 0)
        }
    }

    private static let cache = Mutex<CacheState>(CacheState())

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
        cache.withLock { $0.entries[CacheKey(id: id, contentHash: contentHash)] }
    }

    public static func detect(
        id: UUID,
        contentHash: String,
        imageData: @Sendable () -> Data?
    ) async
    -> [BarcodePayload] {
        let key = CacheKey(id: id, contentHash: contentHash)
        let (hit, startVersion) = cache.withLock { state in
            (state.entries[key], state.version(for: id))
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
        let (hit, startVersion) = cache.withLock { state in
            (state.entries[key], state.version(for: id))
        }
        if let hit { return hit }
        let detected = await detectInBoundedPNG(boundedPNG)
        guard !Task.isCancelled else { return [] }
        storeIfCurrent(detected, key: key, id: id, startVersion: startVersion)
        return detected
    }

    private static func storeIfCurrent(
        _ detected: [BarcodePayload], key: CacheKey, id: UUID, startVersion: (UInt64, UInt64)
    ) {
        cache.withLock { state in
            guard state.version(for: id) == startVersion else { return }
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

    public static func invalidate(id: UUID) {
        cache.withLock { state in
            if state.itemGenerations.count > 1024 {
                state.globalGeneration &+= 1
                state.itemGenerations.removeAll()
            } else {
                state.itemGenerations[id, default: 0] &+= 1
            }
            state.entries = state.entries.filter { $0.key.id != id }
        }
    }

    public static func clearCache() {
        cache.withLock { state in
            state.globalGeneration &+= 1
            state.entries.removeAll()
            state.itemGenerations.removeAll()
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
