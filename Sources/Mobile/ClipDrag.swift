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
                provider.registerDataRepresentation(forTypeIdentifier: identifier, visibility: .all) { completion in
                    if isStoredForm {
                        completion(data, nil)
                    } else {
                        Task.detached(priority: .userInitiated) {
                            let png = await MediaDecoding.current.boundedPNG(
                                from: data, maxPixel: Self.maxFallbackPNGPixel
                            )
                            completion(png, nil)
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
    /// concealment at fulfillment time when an external app requests the clip.
    static func lazyProvider(
        for item: ClipboardItem,
        container: ModelContainer?,
        allowsExternal: Bool,
        allowsNSFW: Bool,
        isAllowed: @escaping @MainActor @Sendable () -> Bool
    )
    -> NSItemProvider {
        let provider = NSItemProvider()
        let clipID = item.id
        guard allowsExternal, item.type != .file else {
            register(clipID, for: clipIDType, on: provider)
            return provider
        }

        let loader = makeLazyLoader(for: item, container: container, allowsNSFW: allowsNSFW, isAllowed: isAllowed)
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
        allowsNSFW: Bool,
        isAllowed: @escaping @MainActor @Sendable () -> Bool
    )
    -> @Sendable () async -> Data? {
        let clipID = item.id
        let requiresNonSecret = item.sensitivityRaw == nil
        if let container {
            return {
                let canProceed = await MainActor.run { isAllowed() }
                guard canProceed else { return nil }
                let locked = await MainActor.run { LockedCollections.current() }
                let policy = SealedClipLoader.Policy(
                    lockedCollectionIDs: locked,
                    requiresNonSecret: requiresNonSecret,
                    allowsNSFW: allowsNSFW,
                    rejectsCredentials: true
                )
                return await SealedClipLoader.load(itemID: clipID, container: container, policy: policy)?.payload
            }
        }
        let sealedCiphertext = item.blob?.encryptedData
        let sealedNonce = item.blob?.nonceData
        let sealedAAD = item.blob?.associatedData
        let expiry = item.timedExpiry
        let sensitivityRaw = item.sensitivityRaw
        let collectionID = item.collectionID
        return {
            let allowed = await MainActor.run {
                guard isAllowed(),
                      expiry.map({ $0 > .now }) != false,
                      sensitivityRaw != SensitivityCategory.credential.rawValue else { return false }
                if let cid = collectionID, LockedCollections.current().contains(cid) { return false }
                return true
            }
            guard allowed, let ciphertext = sealedCiphertext, let nonce = sealedNonce else { return nil }
            return try? BlobEncryption().decrypt(
                .init(ciphertext: ciphertext, nonce: nonce), associatedData: sealedAAD
            )
        }
    }

    private static func registerLazyText(
        for item: ClipboardItem, on provider: NSItemProvider, loader: @escaping @Sendable () async -> Data?
    ) {
        if item.type == .url {
            let preview = item.displayPreviewText.trimmingCharacters(in: .whitespacesAndNewlines)
            if URL(string: preview)?.scheme != nil {
                let urlType = UTType.url.identifier
                provider.registerDataRepresentation(forTypeIdentifier: urlType, visibility: .all) { completion in
                    Task.detached(priority: .userInitiated) {
                        guard let bytes = await loader(),
                              let text = String(data: bytes, encoding: .utf8)?
                                  .trimmingCharacters(in: .whitespacesAndNewlines),
                                  let url = URL(string: text), url.scheme != nil else
                        {
                            completion(nil, CocoaError(.fileReadNoPermission))
                            return
                        }
                        completion(Data(url.absoluteString.utf8), nil)
                    }
                    return nil
                }
            }
        }
        let textType = UTType.utf8PlainText.identifier
        provider.registerDataRepresentation(forTypeIdentifier: textType, visibility: .all) { completion in
            Task.detached(priority: .userInitiated) {
                guard let bytes = await loader(), !bytes.isEmpty else {
                    completion(nil, CocoaError(.fileReadNoPermission))
                    return
                }
                completion(bytes, nil)
            }
            return nil
        }
    }

    private static func registerLazyImage(
        for item: ClipboardItem, on provider: NSItemProvider, loader: @escaping @Sendable () async -> Data?
    ) {
        let storedMime = item.blob?.mimeType ?? item.mimeType ?? UTType.png.identifier
        let identifiers = DragTypes.imageIdentifiers(storedUTI: storedMime)
        let canonicalStored = canonicalUTI(for: storedMime)
        for identifier in identifiers {
            let isStoredForm = identifier != UTType.png.identifier || canonicalStored == UTType.png.identifier
            provider.registerDataRepresentation(forTypeIdentifier: identifier, visibility: .all) { completion in
                Task.detached(priority: .userInitiated) {
                    guard let imageData = await loader(), !imageData.isEmpty else {
                        completion(nil, CocoaError(.fileReadNoPermission))
                        return
                    }
                    if isStoredForm {
                        completion(imageData, nil)
                    } else {
                        let png = await MediaDecoding.current.boundedPNG(
                            from: imageData, maxPixel: Self.maxFallbackPNGPixel
                        )
                        completion(png, nil)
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
