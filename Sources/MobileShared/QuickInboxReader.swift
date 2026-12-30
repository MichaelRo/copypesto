// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif
import UniformTypeIdentifiers

/// Reads text, links and pictures from an `NSItemProvider` into one inbox item within an extension's tight memory
/// limit (ADR 0021, ADR 0022). Shared by `PestoKeyboard` and `PestoShare` with zero `AVFoundation` or `PDFKit`
/// linkage; large photos (e.g. 48 MP HEIC) downsample directly from disk via `CGImageSourceCreateThumbnailAtIndex`.
@MainActor
public enum QuickInboxReader {
    public struct Unreadable: Error {
        public init() {}
    }

    /// How much text is read, how large a picture may be kept as it is, and the longer side a larger one is scaled to.
    public struct Budget: Sendable {
        public let maxTextBytes: Int
        public let keepsOriginalUpTo: Int
        public let maxPixel: Int
        public let allowsFiles: Bool

        public init(maxTextBytes: Int, keepsOriginalUpTo: Int, maxPixel: Int, allowsFiles: Bool) {
            self.maxTextBytes = maxTextBytes
            self.keepsOriginalUpTo = keepsOriginalUpTo
            self.maxPixel = maxPixel
            self.allowsFiles = allowsFiles
        }

        public static let share = Budget(
            maxTextBytes: InboxPolicy.maxTextBytes, keepsOriginalUpTo: InboxPolicy.maxPictureBytes,
            maxPixel: InboxPolicy.maxConvertedPixel, allowsFiles: true
        )
        /// A keyboard has a fraction of a share extension's memory, and the text is copied again to be sealed.
        public static let keyboard = Budget(
            maxTextBytes: 2 * 1024 * 1024, keepsOriginalUpTo: 8 * 1024 * 1024, maxPixel: 2048, allowsFiles: false
        )
    }

    public nonisolated static let maxHTMLBytes = 1_000_000

    public static func item(from providers: [NSItemProvider], budget: Budget = .keyboard) async throws -> InboxItem? {
        guard !providers.flatMap(\.registeredTypeIdentifiers)
            .contains(where: ExclusionRules.concealedTypeMarkers.contains) else { return nil }
        for provider in providers {
            let types = provider.registeredTypeIdentifiers
            guard let choice = SharedContentChoice.choose(
                typeIdentifiers: types, allowingFiles: false
            ) else { continue }
            if let item = try await readBasic(choice, from: provider, budget: budget) {
                return item
            }
        }
        return nil
    }

    public static func readBasic(
        _ choice: SharedContentChoice, from provider: NSItemProvider, budget: Budget
    ) async throws
    -> InboxItem? {
        switch choice {
        case let .picture(type):
            try await picture(of: type, from: provider, keepsOriginal: true, budget: budget)
        case let .pictureToConvert(type):
            try await picture(of: type, from: provider, keepsOriginal: false, budget: budget)
        case .link:
            try await InboxItem.link(url(from: provider))
        case .text:
            try await plainText(from: provider, budget: budget)
        case .pdf, .file:
            nil
        }
    }

    private static func plainText(from provider: NSItemProvider, budget: Budget) async throws -> InboxItem? {
        let registered = provider.registeredTypeIdentifiers
        let utf8 = UTType.utf8PlainText.identifier
        let type = registered.contains(utf8)
            ? utf8 : registered.first { UTType($0)?.conforms(to: .plainText) == true } ?? utf8
        let raw = try await boundedTextData(of: type, from: provider, maxBytes: budget.maxTextBytes)
        let encoding: String.Encoding = type == UTType.utf16PlainText.identifier ? .utf16 : .utf8
        guard let text = String(data: raw, encoding: encoding) else { throw Unreadable() }
        return InboxItem.text(text)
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
                guard let data = try? CollectionFileReader.read(url, maxBytes: maxHTMLBytes) else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: animatedAddress(inHTML: data))
            }
        }
    }

    /// Runs inside the provider's callback while the lent file exists; downsamples oversized or HEIC photos directly
    /// from disk through `CGImageSourceCreateThumbnailAtIndex` without decoding a full uncompressed bitmap (E2).
    private nonisolated static func readPicture(
        at url: URL, type: String, keepsOriginal: Bool, budget: Budget
    ) throws
    -> (Data, String) {
        let resolved = url.resolvingSymlinksInPath()
        if keepsOriginal {
            let maxOriginal = min(budget.keepsOriginalUpTo, InboxPolicy.maxPictureBytes)
            do {
                let data = try CollectionFileReader.read(resolved, maxBytes: maxOriginal)
                switch InboxPolicy.handling(ofStoredPictureType: type, byteCount: data.count) {
                case .keep: return (data, type)
                case .refuse: throw InboxError.tooLarge
                case .scaleDown: break
                }
            } catch CollectionFileReader.ReadError.fileTooLarge {
                if type == UTType.gif.identifier { throw InboxError.tooLarge }
            } catch {
                throw Unreadable()
            }
        }
        guard let png = ImageDownsampler.thumbnailPNG(contentsOf: resolved, maxPixel: budget.maxPixel) else {
            throw Unreadable()
        }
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
