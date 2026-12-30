// SPDX-License-Identifier: MIT
import AVFoundation
import Foundation
import ImageIO
import os
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif
#if PESTO_MOBILE_TESTS
import PestoMobileUI
#endif
import Synchronization
import UniformTypeIdentifiers

/// Share-extension reader (ADR 0021): delegates text, links and photos to `QuickInboxReader`, and handles `.pesto`
/// collection files, PDFs up to `InboxPolicy.maxPDFBytes`, and file/video references with an async poster thumbnail.
/// Lives strictly inside `PestoShare` so `PestoKeyboard` never links `AVFoundation` (K1, E2).
@MainActor
enum InboxItemReader {
    typealias Unreadable = QuickInboxReader.Unreadable
    typealias Budget = QuickInboxReader.Budget

    struct ReadResult {
        let item: InboxItem
        let previewPictureData: Data?
        let fileByteSize: Int?
    }

    private static let collectionFileExtension = "pesto"

    static func item(from providers: [NSItemProvider], budget: Budget = .share) async throws -> InboxItem? {
        try await read(from: providers, budget: budget)?.item
    }

    static func read(from providers: [NSItemProvider], budget: Budget = .share) async throws -> ReadResult? {
        guard !providers.flatMap(\.registeredTypeIdentifiers)
            .contains(where: ExclusionRules.concealedTypeMarkers.contains) else { return nil }
        for provider in providers {
            if budget.allowsFiles, let collection = try await collectionFileIfPresent(from: provider) {
                return collection
            }
            let types = provider.registeredTypeIdentifiers
            guard let choice = SharedContentChoice.choose(
                typeIdentifiers: types, allowingFiles: budget.allowsFiles
            ) else { continue }
            if let result = try await read(choice, from: provider, budget: budget) { return result }
        }
        return nil
    }

    private static func read(
        _ choice: SharedContentChoice, from provider: NSItemProvider, budget: Budget
    ) async throws
    -> ReadResult? {
        switch choice {
        case .picture, .pictureToConvert:
            guard let item = try await QuickInboxReader.readBasic(choice, from: provider, budget: budget) else {
                return nil
            }
            return ReadResult(item: item, previewPictureData: nil, fileByteSize: item.payload.count)
        case .link, .text:
            guard let item = try await QuickInboxReader.readBasic(choice, from: provider, budget: budget) else {
                return nil
            }
            return ReadResult(item: item, previewPictureData: nil, fileByteSize: nil)
        case .pdf:
            return try await pdf(from: provider)
        case let .file(type):
            return try await fileReference(of: type, from: provider)
        }
    }

    private struct LoadedPDF {
        let data: Data?
        let size: Int?
        let tooLarge: Bool
    }

    private static func collectionFileIfPresent(from provider: NSItemProvider) async throws -> ReadResult? {
        let collectionUTI = InboxPolicy.collectionFileTypeIdentifier
        let hasCollectionType = provider.hasItemConformingToTypeIdentifier(collectionUTI)
        var matchedType: String? = hasCollectionType ? collectionUTI : nil
        if matchedType == nil, provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
           let url = try? await fileURLObject(from: provider),
           url.pathExtension.lowercased() == collectionFileExtension
        {
            matchedType = UTType.fileURL.identifier
        }
        guard let loadType = matchedType else { return nil }
        let maxBytes = InboxPolicy.limit(forTypeIdentifier: collectionUTI)
        let bytes: Data = try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: loadType) { url, error in
                guard let url else {
                    continuation.resume(throwing: error ?? Unreadable())
                    return
                }
                do {
                    let data = try CollectionFileReader.read(url, maxBytes: maxBytes)
                    continuation.resume(returning: data)
                } catch CollectionFileReader.ReadError.fileTooLarge {
                    continuation.resume(throwing: InboxError.tooLarge)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
        guard let item = InboxItem.collectionFile(bytes) else { return nil }
        return ReadResult(item: item, previewPictureData: nil, fileByteSize: bytes.count)
    }

    private static func pdf(from provider: NSItemProvider) async throws -> ReadResult? {
        let directURL: URL? = if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            try? await fileURLObject(from: provider)
        } else {
            nil
        }
        let type = UTType.pdf.identifier
        let loaded: LoadedPDF = try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                guard let url else {
                    continuation.resume(throwing: error ?? Unreadable())
                    return
                }
                let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
                do {
                    let bytes = try CollectionFileReader.read(url, maxBytes: InboxPolicy.maxPDFBytes)
                    continuation.resume(returning: LoadedPDF(
                        data: bytes.isEmpty ? nil : bytes,
                        size: size,
                        tooLarge: false
                    ))
                } catch CollectionFileReader.ReadError.fileTooLarge {
                    continuation.resume(returning: LoadedPDF(data: nil, size: size, tooLarge: true))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
        if let bytes = loaded.data, let item = InboxItem.pdf(bytes) {
            let thumb = await Task.detached(priority: .userInitiated) {
                ImageDownsampler.thumbnailPNG(from: bytes, maxPixel: 660)
            }.value
            return ReadResult(item: item, previewPictureData: thumb, fileByteSize: loaded.size ?? bytes.count)
        }
        if let directURL, let item = InboxItem.fileReference(directURL) {
            return ReadResult(item: item, previewPictureData: nil, fileByteSize: loaded.size)
        }
        if loaded.tooLarge { throw InboxError.tooLarge }
        return nil
    }

    private struct CopiedVideo {
        let tempURL: URL?
        let size: Int?
    }

    private static func fileReference(of type: String, from provider: NSItemProvider) async throws -> ReadResult? {
        guard provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
              let directURL = try? await fileURLObject(from: provider) else
        {
            throw Unreadable()
        }
        let isVideo = FileClip.isVideo(directURL)
            || UTType(type)?.conforms(to: .movie) == true
            || UTType(type)?.conforms(to: .video) == true
        if !isVideo {
            let size = try? directURL.resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard let item = InboxItem.fileReference(directURL) else { return nil }
            return ReadResult(item: item, previewPictureData: nil, fileByteSize: size)
        }
        // Copy or link the lent video into a short-lived temp URL inside the callback so we can run structured async
        // `AVAssetImageGenerator.image(at:)` without blocking the provider thread on a `DispatchSemaphore` (E2).
        let copied: CopiedVideo = await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                guard let url else {
                    let size = try? directURL.resourceValues(forKeys: [.fileSizeKey]).fileSize
                    continuation.resume(returning: CopiedVideo(tempURL: nil, size: size))
                    return
                }
                let resolved = url.resolvingSymlinksInPath()
                let values = try? resolved.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                let size = values?.fileSize
                guard values?.isRegularFile == true else {
                    continuation.resume(returning: CopiedVideo(tempURL: nil, size: size))
                    return
                }
                let ext = resolved.pathExtension.isEmpty ? "mov" : resolved.pathExtension
                let scratch = FileManager.default.temporaryDirectory
                    .appendingPathComponent("pesto-poster-\(UUID().uuidString).\(ext)")
                do {
                    do {
                        try FileManager.default.linkItem(at: resolved, to: scratch)
                    } catch {
                        guard let byteSize = size, byteSize <= 250_000_000 else {
                            continuation.resume(returning: CopiedVideo(tempURL: nil, size: size))
                            return
                        }
                        try FileManager.default.copyItem(at: resolved, to: scratch)
                    }
                    continuation.resume(returning: CopiedVideo(tempURL: scratch, size: size))
                } catch {
                    try? FileManager.default.removeItem(at: scratch)
                    continuation.resume(returning: CopiedVideo(tempURL: nil, size: size))
                }
            }
        }
        var poster: Data?
        if let tempURL = copied.tempURL {
            defer { try? FileManager.default.removeItem(at: tempURL) }
            poster = await asyncVideoPosterPNG(at: tempURL, maxPixel: 660)
        }
        guard let item = InboxItem.fileReference(directURL) else { return nil }
        return ReadResult(item: item, previewPictureData: poster, fileByteSize: copied.size)
    }

    // Thread-safety: Apple documents `AVAssetImageGenerator.cancelAllCGImageGeneration()` as thread-safe;
    // the handle is only accessed under `PosterCancelBox`'s `Mutex` to cancel generation on timeout.
    private struct CancelHandle: @unchecked Sendable {
        let asset: AVURLAsset
        let generator: AVAssetImageGenerator
    }

    private final class PosterCancelBox: Sendable {
        private let state = Mutex<CancelHandle?>(nil)

        func install(asset: AVURLAsset, generator: AVAssetImageGenerator) {
            let handle = CancelHandle(asset: asset, generator: generator)
            state.withLock { $0 = handle }
        }

        func cancel() {
            let handle = state.withLock { current -> CancelHandle? in
                defer { current = nil }
                return current
            }
            handle?.generator.cancelAllCGImageGeneration()
            handle?.asset.cancelLoading()
        }
    }

    private nonisolated static func asyncVideoPosterPNG(at url: URL, maxPixel: Int) async -> Data? {
        let cancelBox = PosterCancelBox()
        let cgImage: CGImage? = await withTaskGroup(of: CGImage?.self) { group in
            group.addTask {
                await withTaskCancellationHandler {
                    let asset = AVURLAsset(url: url, options: [
                        AVURLAssetAllowsCellularAccessKey: false,
                        AVURLAssetAllowsExpensiveNetworkAccessKey: false,
                        AVURLAssetAllowsConstrainedNetworkAccessKey: false,
                        AVURLAssetPreferPreciseDurationAndTimingKey: false
                    ])
                    let generator = AVAssetImageGenerator(asset: asset)
                    generator.appliesPreferredTrackTransform = true
                    generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
                    cancelBox.install(asset: asset, generator: generator)
                    if Task.isCancelled {
                        cancelBox.cancel()
                        return nil
                    }
                    return try? await generator.image(at: .zero).image
                } onCancel: {
                    cancelBox.cancel()
                }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(2))
                return nil
            }
            let first = await group.next().flatMap(\.self)
            group.cancelAll()
            return first
        }
        guard let cgImage else { return nil }
        let dest = NSMutableData()
        guard let sink = CGImageDestinationCreateWithData(
            dest as CFMutableData, UTType.png.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(sink, cgImage, nil)
        guard CGImageDestinationFinalize(sink) else { return nil }
        return dest as Data
    }

    private static func fileURLObject(from provider: NSItemProvider) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadObject(ofClass: NSURL.self) { object, error in
                if let url = (object as? NSURL)?.absoluteURL, url.isFileURL {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(throwing: error ?? Unreadable())
                }
            }
        }
    }
}
