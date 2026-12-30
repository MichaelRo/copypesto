// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData
import UniformTypeIdentifiers

/// The id rides along visible to Pesto alone (`.ownProcess`), so a drop on a sidebar collection files the clip and a
/// drop back on the grid is not taken for a new copy.
@MainActor
enum ClipDrag {
    static let clipIDType = UTType(exportedAs: DragTypes.clipIDType)
    static let collectionIDType = UTType(exportedAs: DragTypes.collectionIDType)
    static let externalDropTypes = ItemProviderCapture.acceptedTypes + [clipIDType, collectionIDType]
    private static let maxFallbackPNGPixel = 4096

    static func provider(for content: ClipContent?, clipID: UUID) -> NSItemProvider {
        let provider: NSItemProvider
        switch content {
        case nil:
            provider = NSItemProvider()
        case let .text(text):
            provider = NSItemProvider(object: text as NSString)
        case let .link(url, text):
            provider = NSItemProvider(object: url as NSURL)
            provider.registerObject(text as NSString, visibility: .all)
        case let .picture(data, typeIdentifier):
            provider = NSItemProvider()
            let identifiers = DragTypes.imageIdentifiers(storedUTI: typeIdentifier)
            let canonicalStored = canonicalUTI(for: typeIdentifier)
            for identifier in identifiers {
                let isStoredForm = identifier != UTType.png.identifier || canonicalStored == UTType.png.identifier
                let isRenderedSVG = identifier == UTType.png.identifier && typeIdentifier == DragTypes.svg
                provider.registerDataRepresentation(forTypeIdentifier: identifier, visibility: .all) { completion in
                    if isStoredForm {
                        completion(data, nil)
                    } else {
                        Task.detached(priority: .userInitiated) {
                            let png = isRenderedSVG
                                ? await MediaDecoding.current.svgThumbnailPNG(from: data, maxPixel: 1024)
                                : await MediaDecoding.current.boundedPNG(from: data, maxPixel: Self.maxFallbackPNGPixel)
                            completion(png, png == nil ? CocoaError(.fileReadCorruptFile) : nil)
                        }
                    }
                    return nil
                }
            }
        }
        register(clipID, for: clipIDType, on: provider)
        return provider
    }

    /// Lazy drag provider: decrypts zero bytes on drag start and re-checks History Lock, Collection Lock, expiry, and
    /// live concealment policy at fulfillment time when an external app requests the clip.
    static func lazyProvider(
        for item: ClipboardItem,
        container: ModelContainer?,
        allowsExternal: Bool,
        resolvePolicy: @escaping @MainActor @Sendable () -> SealedClipLoader.Policy?
    )
    -> NSItemProvider {
        let provider = NSItemProvider()
        let clipID = item.id
        guard allowsExternal, item.type != .file else {
            register(clipID, for: clipIDType, on: provider)
            return provider
        }

        let loader = makeLazyLoader(for: item, container: container, resolvePolicy: resolvePolicy)
        switch item.type {
        case .text, .code, .color, .url:
            registerLazyText(for: item, on: provider, loader: loader)
        case .image:
            registerLazyImage(for: item, on: provider, loader: loader)
        case .file:
            break
        }
        register(clipID, for: clipIDType, on: provider)
        return provider
    }

    private static func canonicalUTI(for stored: String) -> String {
        switch stored {
        case "public.gif": UTType.gif.identifier
        case "public.webp": "org.webmproject.webp"
        default: stored
        }
    }

    private static func makeLazyLoader(
        for item: ClipboardItem,
        container: ModelContainer?,
        resolvePolicy: @escaping @MainActor @Sendable () -> SealedClipLoader.Policy?
    )
    -> @Sendable () async -> Data? {
        let clipID = item.id
        if let container {
            return {
                guard let policy = await MainActor.run(body: resolvePolicy) else { return nil }
                return await SealedClipLoader.load(itemID: clipID, container: container, policy: policy)?.payload
            }
        }
        let sealedCiphertext = item.blob?.encryptedData
        let sealedNonce = item.blob?.nonceData
        let sealedAAD = item.blob?.associatedData
        let previewFallback: Data? = item.type != .image && !item.displayPreviewText.isEmpty
            ? Data(item.displayPreviewText.utf8) : nil
        let expiry = item.timedExpiry
        let sensitivityRaw = item.sensitivityRaw
        let isKeptConcealed = item.sensitivityRaw != nil && item.isKeptConcealedCopy
        let isNSFW = item.isNSFW
        let isAlwaysCovered = item.isAlwaysCovered
        let collectionID = item.collectionID
        return {
            guard let policy = await MainActor.run(body: resolvePolicy) else { return nil }
            guard expiry.map({ $0 > .now }) != false else { return nil }
            if let collectionID, policy.lockedCollectionIDs.contains(collectionID) { return nil }
            if policy.rejectsCredentials, isKeptConcealed { return nil }
            if policy.requiresNonSecret, sensitivityRaw != nil { return nil }
            let covered = isAlwaysCovered || (isNSFW && policy.nsfwMode.detectsContent)
            if covered, !policy.isNSFWRevealed { return nil }
            if let ciphertext = sealedCiphertext, let nonce = sealedNonce {
                return try? BlobEncryption().decrypt(
                    .init(ciphertext: ciphertext, nonce: nonce), associatedData: sealedAAD
                )
            }
            return previewFallback
        }
    }

    private static func registerLazyText(
        for item: ClipboardItem, on provider: NSItemProvider, loader: @escaping @Sendable () async -> Data?
    ) {
        if item.type == .url {
            provider.registerObject(ofClass: NSURL.self, visibility: .all) { completion in
                Task.detached(priority: .userInitiated) {
                    guard let bytes = await loader(),
                          let text = String(data: bytes, encoding: .utf8)?
                              .trimmingCharacters(in: .whitespacesAndNewlines),
                              let url = URL(string: text), url.scheme != nil else
                    {
                        completion(nil, CocoaError(.fileReadNoPermission))
                        return
                    }
                    completion(url as NSURL, nil)
                }
                return nil
            }
        }
        provider.registerObject(ofClass: NSString.self, visibility: .all) { completion in
            Task.detached(priority: .userInitiated) {
                guard let bytes = await loader(),
                      let text = String(data: bytes, encoding: .utf8), !text.isEmpty else
                {
                    completion(nil, CocoaError(.fileReadNoPermission))
                    return
                }
                completion(text as NSString, nil)
            }
            return nil
        }
    }

    private static func registerLazyImage(
        for item: ClipboardItem, on provider: NSItemProvider, loader: @escaping @Sendable () async -> Data?
    ) {
        let storedMime = item.blob?.mimeType ?? item.mimeType ?? UTType.png.identifier
        let stripMetadata = AppDefaults.store.value(for: Setting.stripMetadataOnDragOut)
        let exportMime = ImageDownsampler.dragExportFileUTI(storedUTI: storedMime, stripMetadata: stripMetadata)
        let identifiers = DragTypes.imageIdentifiers(storedUTI: exportMime)
        let canonicalStored = canonicalUTI(for: exportMime)
        for identifier in identifiers {
            let isStoredForm = identifier != UTType.png.identifier || canonicalStored == UTType.png.identifier
            let isRenderedSVG = identifier == UTType.png.identifier && storedMime == DragTypes.svg
            provider.registerDataRepresentation(forTypeIdentifier: identifier, visibility: .all) { completion in
                Task.detached(priority: .userInitiated) {
                    guard let rawData = await loader(), !rawData.isEmpty else {
                        completion(nil, CocoaError(.fileReadNoPermission))
                        return
                    }
                    guard let exported = ImageDownsampler.dragExportPicture(
                        from: rawData, storedUTI: storedMime, stripMetadata: stripMetadata
                    ) else {
                        completion(nil, CocoaError(.fileReadCorruptFile))
                        return
                    }
                    let imageData = exported.data
                    if isStoredForm {
                        completion(imageData, nil)
                    } else {
                        let png = isRenderedSVG
                            ? await MediaDecoding.current.svgThumbnailPNG(from: imageData, maxPixel: 1024)
                            : await MediaDecoding.current.boundedPNG(
                                from: imageData, maxPixel: Self.maxFallbackPNGPixel
                            )
                        completion(png, png == nil ? CocoaError(.fileReadCorruptFile) : nil)
                    }
                }
                return nil
            }
        }
    }

    static func collectionProvider(for collectionID: UUID) -> NSItemProvider {
        let provider = NSItemProvider()
        register(collectionID, for: collectionIDType, on: provider)
        return provider
    }

    /// True for any internal Pesto drag (clip OR collection chip) so cancelling a chip drag over the grid is never
    /// misread as an external drop.
    static func isOwnDrag(_ providers: [NSItemProvider]) -> Bool {
        providers.contains {
            $0.hasItemConformingToTypeIdentifier(clipIDType.identifier)
                || $0.hasItemConformingToTypeIdentifier(collectionIDType.identifier)
        }
    }

    static func clipID(in providers: [NSItemProvider]) async -> UUID? {
        await withCheckedContinuation { continuation in
            if !loadClipID(from: providers, then: { continuation.resume(returning: $0) }) {
                continuation.resume(returning: nil)
            }
        }
    }

    static func clipIDs(in providers: [NSItemProvider]) async -> [UUID] {
        let identifier = clipIDType.identifier
        let matching = providers.filter { $0.hasItemConformingToTypeIdentifier(identifier) }
        guard !matching.isEmpty else { return [] }
        var result: [UUID] = []
        result.reserveCapacity(matching.count)
        for provider in matching {
            let id: UUID? = await withCheckedContinuation { continuation in
                provider.loadDataRepresentation(forTypeIdentifier: identifier) { data, _ in
                    let parsed = data.flatMap { String(data: $0, encoding: .utf8) }.flatMap(UUID.init(uuidString:))
                    continuation.resume(returning: parsed)
                }
            }
            if let id, !result.contains(id) { result.append(id) }
        }
        return result
    }

    static func loadClipIDs(
        from providers: [NSItemProvider], then completion: @escaping @MainActor @Sendable ([UUID]) -> Void
    )
    -> Bool {
        let identifier = clipIDType.identifier
        guard providers.contains(where: { $0.hasItemConformingToTypeIdentifier(identifier) }) else { return false }
        Task { @MainActor in
            let ids = await clipIDs(in: providers)
            completion(ids)
        }
        return true
    }

    static func loadClipID(
        from providers: [NSItemProvider], then completion: @escaping @MainActor @Sendable (UUID?) -> Void
    )
    -> Bool {
        loadUUID(for: clipIDType, from: providers, then: completion)
    }

    static func loadCollectionID(
        from providers: [NSItemProvider], then completion: @escaping @MainActor @Sendable (UUID?) -> Void
    )
    -> Bool {
        loadUUID(for: collectionIDType, from: providers, then: completion)
    }

    private static func register(_ id: UUID, for type: UTType, on provider: NSItemProvider) {
        let idData = Data(id.uuidString.utf8)
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .ownProcess) { completion in
            completion(idData, nil)
            return nil
        }
    }

    private static func loadUUID(
        for type: UTType, from providers: [NSItemProvider],
        then completion: @escaping @MainActor @Sendable (UUID?) -> Void
    )
    -> Bool {
        let identifier = type.identifier
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(identifier) }) else {
            return false
        }
        provider.loadDataRepresentation(forTypeIdentifier: identifier) { data, _ in
            let id = data.flatMap { String(data: $0, encoding: .utf8) }.flatMap(UUID.init(uuidString:))
            Task { @MainActor in completion(id) }
        }
        return true
    }
}
