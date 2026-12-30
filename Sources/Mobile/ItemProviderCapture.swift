// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import UIKit
import UniformTypeIdentifiers

/// Reads what the Paste button or a drop delivered, choosing as the share extension does (`SharedContentChoice`).
@MainActor
enum ItemProviderCapture {
    typealias Choice = SharedContentChoice

    nonisolated static let acceptedTypes: [UTType] = [.image, .pdf, .url, .plainText, .movie, .audio, .fileURL, .item]

    nonisolated static func choose(typeIdentifiers: [String]) -> Choice? {
        SharedContentChoice.choose(typeIdentifiers: typeIdentifiers, allowingFiles: true)
    }

    struct Unreadable: Error {}

    /// A password manager's copy carries a concealed or transient marker (security invariant 6): nothing of it is
    /// read, from any item, whether the marker is on the pasteboard or on one provider.
    static func isConcealed(_ providers: [NSItemProvider], pasteboardTypes: [String] = []) -> Bool {
        let types = pasteboardTypes + providers.flatMap(\.registeredTypeIdentifiers)
        return types.contains(where: ExclusionRules.concealedTypeMarkers.contains)
    }

    static func capture(
        from providers: [NSItemProvider], pasteboardTypes: [String] = []
    ) async throws
    -> PasteboardCapture? {
        guard !isConcealed(providers, pasteboardTypes: pasteboardTypes) else { return nil }
        for provider in providers {
            guard let choice = choose(typeIdentifiers: provider.registeredTypeIdentifiers) else { continue }
            if let capture = try await capture(choice, from: provider) { return capture }
        }
        return nil
    }

    /// Reads every dropped provider in order (up to `maxBatchCount`) so multi-item drops from Photos or Files in iPad
    /// Split View keep all dropped clips instead of silently discarding everything after the first.
    static let maxBatchCount = 50

    static func captureAll(
        from providers: [NSItemProvider], pasteboardTypes: [String] = []
    ) async throws
    -> (captures: [PasteboardCapture], firstError: (any Error)?) {
        guard !isConcealed(providers, pasteboardTypes: pasteboardTypes) else { return ([], nil) }
        var captures: [PasteboardCapture] = []
        var firstError: (any Error)?
        for provider in providers.prefix(maxBatchCount) {
            guard let choice = choose(typeIdentifiers: provider.registeredTypeIdentifiers) else { continue }
            do {
                if let capture = try await capture(choice, from: provider) {
                    captures.append(capture)
                }
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if captures.isEmpty, let firstError { throw firstError }
        return (captures, firstError)
    }

    private static func capture(_ choice: Choice, from provider: NSItemProvider) async throws -> PasteboardCapture? {
        switch choice {
        case let .picture(type):
            let bytes = try await boundedData(
                of: type, from: provider, maxBytes: ClipSizePolicy.maxOtherBytes
            )
            let capture = ClipCapture.picture(bytes, typeIdentifier: type)
            return await capture?.with(sourceImageURL: animatedAddress(from: provider))
        case let .pictureToConvert(type):
            try Task.checkCancellation()
            let png = try await convertedPNG(of: type, from: provider)
            try Task.checkCancellation()
            return await ClipCapture.picture(png, typeIdentifier: UTType.png.identifier)?
                .with(sourceImageURL: animatedAddress(from: provider))
        case .pdf:
            let pdfData = try await boundedData(
                of: UTType.pdf.identifier, from: provider, maxBytes: InboxPolicy.maxPDFBytes
            )
            if !pdfData.isEmpty {
                return ClipCapture.picture(pdfData, typeIdentifier: UTType.pdf.identifier)
            }
            return nil
        case .link:
            return try await ClipCapture.link(url(from: provider))
        case .text:
            let registered = provider.registeredTypeIdentifiers
            let utf8 = UTType.utf8PlainText.identifier
            let type = registered.contains(utf8)
                ? utf8 : registered.first { UTType($0)?.conforms(to: .plainText) == true } ?? utf8
            let raw = try await boundedData(of: type, from: provider, maxBytes: ClipSizePolicy.maxTextBytes)
            let encoding: String.Encoding = type == UTType.utf16PlainText.identifier ? .utf16 : .utf8
            guard let text = String(data: raw, encoding: encoding) else { throw Unreadable() }
            return ClipCapture.text(text)
        case .file:
            guard provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else { return nil }
            let direct = try await loadFileURLObject(from: provider)
            return ClipCapture.fileReference(direct)
        }
    }

    private static func boundedPDFData(from provider: NSItemProvider) async throws -> Data {
        try await boundedFileRepresentation(
            of: UTType.pdf.identifier,
            from: provider,
            maxBytes: InboxPolicy.maxPDFBytes
        )
    }

    /// Reads via `loadFileRepresentation` + `CollectionFileReader.read(..., maxBytes:)` first so oversized external
    /// drops fail before allocating unbounded RAM; falls back to `loadDataRepresentation` with a post-read cap if the
    /// source app only exposes in-memory data.
    private static func boundedData(
        of typeIdentifier: String, from provider: NSItemProvider, maxBytes: Int
    ) async throws
    -> Data {
        do {
            return try await boundedFileRepresentation(of: typeIdentifier, from: provider, maxBytes: maxBytes)
        } catch CollectionFileReader.ReadError.fileTooLarge {
            throw ClipSizePolicy.TooLarge(message: ClipSizePolicy.message(
                byteCount: maxBytes + 1_048_576, typeIdentifier: typeIdentifier
            ))
        } catch is CancellationError {
            throw CancellationError()
        } catch CollectionFileReader.ReadError.notARegularFile {
            throw Unreadable()
        } catch {
            let loaded = try await data(of: typeIdentifier, from: provider)
            guard loaded.count <= maxBytes else {
                throw ClipSizePolicy.TooLarge(message: ClipSizePolicy.message(
                    byteCount: loaded.count, typeIdentifier: typeIdentifier
                ))
            }
            return loaded
        }
    }

    private static func boundedFileRepresentation(
        of typeIdentifier: String, from provider: NSItemProvider, maxBytes: Int
    ) async throws
    -> Data {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, error in
                guard let url else {
                    continuation.resume(throwing: error ?? Unreadable())
                    return
                }
                continuation.resume(with: Result {
                    try CollectionFileReader.read(url, maxBytes: maxBytes)
                })
            }
        }
    }

    private static func loadFileURLObject(from provider: NSItemProvider) async throws -> URL {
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

    /// Safari's Copy Image on a GIF hands over the first frame and an HTML flavour that names the GIF; the address is
    /// kept so the whole animation can be fetched after the still is saved (ADR 0005).
    nonisolated static func animatedAddress(inHTML data: Data?) -> URL? {
        guard let data, data.count <= maxHTMLBytes, let html = String(data: data, encoding: .utf8) else { return nil }
        return ImageSourceAddress.animatedPictureURL(inHTML: html)
    }

    nonisolated static let maxHTMLBytes = 1_000_000

    private static func animatedAddress(from provider: NSItemProvider) async -> URL? {
        let html = UTType.html.identifier
        guard provider.hasItemConformingToTypeIdentifier(html),
              let data = try? await boundedData(of: html, from: provider, maxBytes: maxHTMLBytes) else { return nil }
        return animatedAddress(inHTML: data)
    }

    /// A URL object's `public.url` data is an archive, not its text (Safari's drag, the Paste button), so the provider
    /// is asked for the object, as the share extension does.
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

    private static func convertedPNG(of typeIdentifier: String, from provider: NSItemProvider) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, error in
                guard let url else {
                    continuation.resume(throwing: error ?? Unreadable())
                    return
                }
                if let png = ImageDownsampler.thumbnailPNG(contentsOf: url, maxPixel: InboxPolicy.maxConvertedPixel) {
                    continuation.resume(returning: png)
                } else {
                    continuation.resume(throwing: Unreadable())
                }
            }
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
