// SPDX-License-Identifier: MIT
import AVFoundation
import Foundation
import ImageIO
import os
import PestoCore
import UniformTypeIdentifiers

/// Reads what another app shared, or what the keyboard saves from the clipboard (ADR 0022), into one inbox item within
/// the extension's memory limit: a picture is read from its file only when it is small enough to keep as it is, and
/// otherwise scaled down from the file by ImageIO (a GIF too large to keep whole is refused, not reduced to its first
/// frame). PDFs up to `InboxPolicy.maxPDFBytes` are kept sealed; videos and larger/other files become lightweight file
/// references with an optional poster thumbnail for preview.
@MainActor
enum InboxItemReader {
    struct Unreadable: Error {}

    struct ReadResult {
        let item: InboxItem
        /// Optional preview image (e.g. video poster frame or PDF first page) shown in the share sheet without copying
        /// large binary payloads into the store.
        let previewPictureData: Data?
        let fileByteSize: Int?
    }

    /// How much text is read, how large a picture may be kept as it is, and the longer side a larger one is scaled to.
    struct Budget {
        let maxTextBytes: Int
        let keepsOriginalUpTo: Int
        let maxPixel: Int
        let allowsFiles: Bool

        static let share = Budget(
            maxTextBytes: InboxPolicy.maxTextBytes, keepsOriginalUpTo: InboxPolicy.maxPictureBytes,
            maxPixel: InboxPolicy.maxConvertedPixel, allowsFiles: true
        )
        /// A keyboard has a fraction of a share extension's memory, and the text is copied again to be sealed.
        static let keyboard = Budget(
            maxTextBytes: 2 * 1024 * 1024, keepsOriginalUpTo: 8 * 1024 * 1024, maxPixel: 2048, allowsFiles: false
        )
    }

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
        case let .picture(type):
            guard let item = try await picture(of: type, from: provider, keepsOriginal: true, budget: budget) else {
                return nil
            }
            return ReadResult(item: item, previewPictureData: nil, fileByteSize: item.payload.count)
        case let .pictureToConvert(type):
            guard let item = try await picture(of: type, from: provider, keepsOriginal: false, budget: budget) else {
                return nil
            }
            return ReadResult(item: item, previewPictureData: nil, fileByteSize: item.payload.count)
        case .pdf:
            return try await pdf(from: provider)
        case .link:
            guard let item = try await InboxItem.link(url(from: provider)) else { return nil }
            return ReadResult(item: item, previewPictureData: nil, fileByteSize: nil)
        case .text:
            let registered = provider.registeredTypeIdentifiers
            let utf8 = UTType.utf8PlainText.identifier
            let type = registered.contains(utf8)
                ? utf8 : registered.first { UTType($0)?.conforms(to: .plainText) == true } ?? utf8
            let raw = try await boundedTextData(of: type, from: provider, maxBytes: budget.maxTextBytes)
            let encoding: String.Encoding = type == UTType.utf16PlainText.identifier ? .utf16 : .utf8
            guard let text = String(data: raw, encoding: encoding) else { throw Unreadable() }
            guard let item = InboxItem.text(text) else { return nil }
            return ReadResult(item: item, previewPictureData: nil, fileByteSize: nil)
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
        let collectionUTI = CollectionFileType.identifier
        let hasCollectionType = provider.hasItemConformingToTypeIdentifier(collectionUTI)
        var matchedType: String? = hasCollectionType ? collectionUTI : nil
        if matchedType == nil, provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
           let url = try? await fileURLObject(from: provider),
           url.pathExtension.lowercased() == CollectionFileType.fileExtension
        {
            matchedType = UTType.fileURL.identifier
        }
        guard let loadType = matchedType else { return nil }
        let maxBytes = InboxPolicy.limit(forTypeIdentifier: InboxPolicy.collectionFileTypeIdentifier)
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

    private struct LoadedFile {
        let poster: Data?
        let size: Int?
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
        let info: LoadedFile = await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                guard let url else {
                    let size = try? directURL.resourceValues(forKeys: [.fileSizeKey]).fileSize
                    continuation.resume(returning: LoadedFile(poster: nil, size: size))
                    return
                }
                let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
                // Extract the video frame before the provider's temporary URL disappears when this callback returns.
                let poster = syncVideoPosterPNG(at: url, maxPixel: 660)
                continuation.resume(returning: LoadedFile(poster: poster, size: size))
            }
        }
        guard let item = InboxItem.fileReference(directURL) else { return nil }
        return ReadResult(item: item, previewPictureData: info.poster, fileByteSize: info.size)
    }

    private nonisolated static func syncVideoPosterPNG(at url: URL, maxPixel: Int) -> Data? {
        let asset = AVURLAsset(url: url, options: [
            AVURLAssetAllowsCellularAccessKey: false,
            AVURLAssetAllowsExpensiveNetworkAccessKey: false,
            AVURLAssetAllowsConstrainedNetworkAccessKey: false,
            AVURLAssetPreferPreciseDurationAndTimingKey: false
        ])
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        let semaphore = DispatchSemaphore(value: 0)
        let holder = OSAllocatedUnfairLock<CGImage?>(initialState: nil)
        generator.generateCGImageAsynchronously(for: .zero) { image, _, _ in
            holder.withLock { $0 = image }
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + 2) == .timedOut {
            generator.cancelAllCGImageGeneration()
            return nil
        }
        guard let cgImage = holder.withLock({ $0 }) else { return nil }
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

    private static func picture(
        of type: String, from provider: NSItemProvider, keepsOriginal: Bool, budget: Budget
    ) async throws
    -> InboxItem? {
        let payload: (Data, String) = try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                guard let url else {
                    continuation.resume(throwing: error ?? Unreadable())
                    return
                }
                continuation.resume(with: Result {
                    try readPicture(at: url, type: type, keepsOriginal: keepsOriginal, budget: budget)
                })
            }
        }
        let sourceURL = (payload.1 == UTType.gif.identifier || !LinkPreviewPolicy.isEnabled())
            ? nil
            : await animatedAddress(from: provider)
        return InboxItem(typeIdentifier: payload.1, payload: payload.0, createdAt: .now, sourceImageURL: sourceURL)
    }

    nonisolated static let maxHTMLBytes = 1_000_000

    nonisolated static func animatedAddress(inHTML data: Data?) -> URL? {
        guard let data, data.count <= maxHTMLBytes, let html = String(data: data, encoding: .utf8) else { return nil }
        return ImageSourceAddress.animatedPictureURL(inHTML: html)
    }

    private static func animatedAddress(from provider: NSItemProvider) async -> URL? {
        let html = UTType.html.identifier
        guard provider.hasItemConformingToTypeIdentifier(html) else { return nil }
        return await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: html) { url, _ in
                guard let url else {
                    continuation.resume(returning: nil)
                    return
                }
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? Int.max
                guard size <= maxHTMLBytes, let data = try? Data(contentsOf: url) else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: animatedAddress(inHTML: data))
            }
        }
    }

    /// Runs inside the provider's callback, while the file it lent still exists.
    private nonisolated static func readPicture(
        at url: URL, type: String, keepsOriginal: Bool, budget: Budget
    ) throws
    -> (Data, String) {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? Int.max
        if keepsOriginal {
            switch InboxPolicy.handling(ofStoredPictureType: type, byteCount: size) {
            case .keep where size <= budget.keepsOriginalUpTo: return try (Data(contentsOf: url), type)
            case .keep where type == UTType.gif.identifier, .refuse: throw InboxError.tooLarge
            case .keep, .scaleDown: break
            }
        }
        let png = ImageDownsampler.thumbnailPNG(contentsOf: url, maxPixel: budget.maxPixel)
        guard let png else { throw Unreadable() }
        guard png.count <= InboxPolicy.maxPictureBytes else { throw InboxError.tooLarge }
        return (png, UTType.png.identifier)
    }

    /// Safari's `public.url` data is an archived URL, not its text, so the provider is asked for the object.
    private static func url(from provider: NSItemProvider) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadObject(ofClass: NSURL.self) { object, error in
                if let url = (object as? NSURL)?.absoluteURL {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(throwing: error ?? Unreadable())
                }
            }
        }
    }

    /// Reads plain text via a file representation first so oversized copies are rejected by file size before loading
    /// their bytes into extension memory (ADR 0022). Falls back to `loadDataRepresentation` only when the provider
    /// does not vend a file representation.
    private static func boundedTextData(
        of typeIdentifier: String,
        from provider: NSItemProvider,
        maxBytes: Int
    ) async throws
    -> Data {
        do {
            return try await withCheckedThrowingContinuation { continuation in
                _ = provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, error in
                    guard let url else {
                        continuation.resume(throwing: error ?? Unreadable())
                        return
                    }
                    do {
                        let bytes = try CollectionFileReader.read(url, maxBytes: maxBytes)
                        continuation.resume(returning: bytes)
                    } catch CollectionFileReader.ReadError.fileTooLarge {
                        continuation.resume(throwing: InboxError.tooLarge)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } catch InboxError.tooLarge {
            throw InboxError.tooLarge
        } catch {
            let raw = try await data(of: typeIdentifier, from: provider)
            guard raw.count <= maxBytes else { throw InboxError.tooLarge }
            return raw
        }
    }

    private static func data(of typeIdentifier: String, from provider: NSItemProvider) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: typeIdentifier) { data, error in
                if let data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: error ?? Unreadable())
                }
            }
        }
    }
}
