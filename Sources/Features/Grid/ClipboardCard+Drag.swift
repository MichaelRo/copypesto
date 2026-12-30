// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Drag provider

extension ClipboardCard {
    private static let maxFallbackPNGPixel = 4096

    func makeItemProvider() -> NSItemProvider {
        let provider = NSItemProvider()
        let lockedCollections = LockedCollections.current()
        let isInLockedCollection = item.collectionID.map { lockedCollections.contains($0) } ?? false
        let allowsExternal = previewsAllowed
            && mayFetchPreview()
            && concealment.allowsExternalDrag
            && !isInLockedCollection
            && item.timedExpiry.map { $0 > .now } != false

        if allowsExternal {
            switch item.type {
            case .text, .code, .url, .color: registerText(on: provider)
            case .image: registerImage(on: provider)
            case .file: registerFiles(on: provider)
            }
        }
        // Only register the internal own-process clip id when no content representation was added (a locked, covered,
        // secret, or expired card dragged to a collection chip): macOS SwiftUI's drag bridge ignores `.ownProcess` and
        // wraps custom data UTIs in an `NSFilePromiseProvider` ahead of text, causing apps like Notes to drop a file
        // containing the clip UUID instead of text.
        if provider.registeredTypeIdentifiers.isEmpty {
            let clipID = item.id.uuidString
            provider.registerDataRepresentation(
                forTypeIdentifier: DragTypes.clipIDType, visibility: .ownProcess
            ) { done in
                done(Data(clipID.utf8), nil)
                return nil
            }
        }
        return provider
    }

    static func offersFileRepresentation(for item: ClipboardItem) -> Bool {
        item.sensitivityRaw == nil && !item.isNSFW && !item.isAlwaysCovered
    }

    private func makeLazyLoader() -> @Sendable () async -> Data? {
        let itemID = item.id
        let container = item.modelContext?.container
        let mayFetch = mayFetchPreview
        let allowsNSFW = !concealment.isNSFWBlurred
        let requiresNonSecret = item.sensitivityRaw == nil
        let isInLockedCheck = item.collectionID
        if let container {
            return {
                let allowed = await MainActor.run {
                    guard mayFetch() else { return false }
                    if let cid = isInLockedCheck, LockedCollections.current().contains(cid) { return false }
                    return true
                }
                guard allowed else { return nil }
                let locked = await MainActor.run { LockedCollections.current() }
                let policy = SealedClipLoader.Policy(
                    lockedCollectionIDs: locked,
                    requiresNonSecret: requiresNonSecret,
                    allowsNSFW: allowsNSFW,
                    rejectsCredentials: true
                )
                return await SealedClipLoader.load(itemID: itemID, container: container, policy: policy)?.payload
            }
        }
        // Unpersisted in-memory item (used by unit tests): capture only immutable sealed/value fields (Sendable) and
        // still decrypt lazily while re-checking `mayFetchPreview()` and locks at fulfillment time.
        let sealedCiphertext = item.blob?.encryptedData
        let sealedNonce = item.blob?.nonceData
        let sealedAAD = item.blob?.associatedData
        let previewFallback: Data? = item.type != .image && !item.displayPreviewText.isEmpty
            ? Data(item.displayPreviewText.utf8) : nil
        let expiry = item.timedExpiry
        let sensitivityRaw = item.sensitivityRaw
        return {
            let allowed = await MainActor.run {
                guard mayFetch(),
                      expiry.map({ $0 > .now }) != false,
                      sensitivityRaw != SensitivityCategory.credential.rawValue else { return false }
                if let cid = isInLockedCheck, LockedCollections.current().contains(cid) { return false }
                return true
            }
            guard allowed else { return nil }
            if let ciphertext = sealedCiphertext, let nonce = sealedNonce {
                return try? BlobEncryption().decrypt(
                    .init(ciphertext: ciphertext, nonce: nonce),
                    associatedData: sealedAAD
                )
            }
            return previewFallback
        }
    }

    private func registerText(on provider: NSItemProvider) {
        let loader = makeLazyLoader()
        // A URL is offered as a URL first so browsers and link fields treat it as a hyperlink.
        if item.type == .url {
            let trimmedPreview = item.displayPreviewText.trimmingCharacters(in: .whitespacesAndNewlines)
            if URL(string: trimmedPreview)?.scheme != nil {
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
        // Register `public.utf8-plain-text` lazily so zero bytes are decrypted on drag start and History Lock is
        // re-checked at drop time.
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

    private func registerImage(on provider: NSItemProvider) {
        guard let storedMime = item.blob?.mimeType ?? item.mimeType else { return }
        let loader = makeLazyLoader()
        let identifiers = DragTypes.imageIdentifiers(storedUTI: storedMime)
        let canonicalStored = switch storedMime {
        case "public.gif": UTType.gif.identifier
        case "public.webp": "org.webmproject.webp"
        default: storedMime
        }
        let offersFile = Self.offersFileRepresentation(for: item)
        if offersFile {
            provider.suggestedName = ImageExport.baseName(
                title: item.customTitle, date: item.timestamp, untitledPrefix: "Pesto picture"
            )
        }
        for identifier in identifiers {
            let isStoredForm = identifier != UTType.png.identifier || canonicalStored == UTType.png.identifier
            let isRenderedSVG = identifier == UTType.png.identifier && storedMime == DragTypes.svg
            if isStoredForm, offersFile {
                // Register the file under its real image/PDF UTI (never `public.file-url`, which claims binary bytes
                // are a UTF-8 file URL and crashes SwiftUI's `PasteboardUtility.loadFileSystemItem`). Never write a
                // secret or locked clip to disk.
                let name = DragFile.fileName(
                    title: item.customTitle, date: item.timestamp,
                    fileExtension: ImageExport.fileExtension(forUTI: storedMime)
                )
                registerFile(on: provider, type: identifier, name: name, loader: loader)
            } else {
                provider.registerDataRepresentation(forTypeIdentifier: identifier, visibility: .all) { completion in
                    Task.detached(priority: .userInitiated) {
                        guard let imageData = await loader(), !imageData.isEmpty else {
                            completion(nil, CocoaError(.fileReadNoPermission))
                            return
                        }
                        if isRenderedSVG {
                            await completion(
                                MediaDecoding.current.svgThumbnailPNG(from: imageData, maxPixel: 1024),
                                nil
                            )
                        } else if isStoredForm {
                            completion(imageData, nil)
                        } else {
                            await completion(
                                MediaDecoding.current.boundedPNG(
                                    from: imageData, maxPixel: Self.maxFallbackPNGPixel
                                ),
                                nil
                            )
                        }
                    }
                    return nil
                }
            }
        }
    }

    private func registerFile(
        on provider: NSItemProvider, type: String, name: String, loader: @escaping @Sendable () async -> Data?
    ) {
        provider.registerFileRepresentation(forTypeIdentifier: type, fileOptions: [], visibility: .all) { completion in
            Task.detached(priority: .userInitiated) {
                guard let data = await loader(), !data.isEmpty else {
                    completion(nil, false, CocoaError(.fileReadNoPermission))
                    return
                }
                let file = DragFile.write(data, named: name)
                if let file {
                    DragFile.scheduleCleanup(of: file)
                }
                completion(file, false, file == nil ? CocoaError(.fileWriteUnknown) : nil)
            }
            return nil
        }
    }

    private func registerFiles(on provider: NSItemProvider) {
        // Never hand out another Mac's local filesystem paths for synced remote file clips.
        guard !item.isRemote, item.syncOrigin == nil else { return }
        let urls = FileClip.urls(from: item.displayPreviewText)
        guard !urls.isEmpty else { return }
        let mayFetch = mayFetchPreview
        let collectionID = item.collectionID
        let expiry = item.timedExpiry
        let paths = urls.map(\.path)
        if let first = urls.first {
            let firstData = first.dataRepresentation
            let fileURLType = UTType.fileURL.identifier
            provider.registerDataRepresentation(forTypeIdentifier: fileURLType, visibility: .all) { completion in
                Task { @MainActor in
                    guard mayFetch(), expiry.map({ $0 > .now }) != false,
                          collectionID.map({ !LockedCollections.current().contains($0) }) != false else
                    {
                        completion(nil, CocoaError(.fileReadNoPermission))
                        return
                    }
                    completion(firstData, nil)
                }
                return nil
            }
        }
        if let data = try? PropertyListSerialization.data(fromPropertyList: paths, format: .xml, options: 0) {
            provider.registerDataRepresentation(
                forTypeIdentifier: DragTypes.filenamesPboardType,
                visibility: .all
            ) { completion in
                Task { @MainActor in
                    guard mayFetch(), expiry.map({ $0 > .now }) != false,
                          collectionID.map({ !LockedCollections.current().contains($0) }) != false else
                    {
                        completion(nil, CocoaError(.fileReadNoPermission))
                        return
                    }
                    completion(data, nil)
                }
                return nil
            }
        }
    }
}
