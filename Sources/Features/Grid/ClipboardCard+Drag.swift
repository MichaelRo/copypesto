// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Drag provider

extension ClipboardCard {
    private static let maxFallbackPNGPixel = 4096

    /// Whether the drag preview must conceal clip content (secrets, NSFW, Always Cover, privacy blur, pending scan,
    /// or locked history).
    var isDragPreviewConcealed: Bool {
        hidesItsContent || waitsForVerdict || item.analysisPending || !previewsAllowed
    }

    /// Safe single-line title for the compact drag platter. Under screen-share/privacy cover, pending scan, or locked
    /// history, never distinguishes `"Secret"` from `"Hidden clip"` (`CoverFacts`, ADR 0003).
    var dragPreviewTitle: String {
        guard isDragPreviewConcealed else { return dragPreviewSummary }
        if isCoveredForPrivacy || waitsForVerdict || item.analysisPending || !previewsAllowed {
            return String(localized: "Hidden clip")
        }
        return item.sensitivityRaw != nil ? String(localized: "Secret") : String(localized: "Hidden clip")
    }

    /// Compact opaque drag platter (~188×40 pt) so dragging a full-size card over 24 pt collection chips never
    /// obscures the drop targets, and never renders unmasked secret, NSFW, pending, or privacy-covered content.
    var compactDragPreview: some View {
        let concealed = isDragPreviewConcealed
        return HStack(spacing: 8) {
            dragPreviewLeading(concealed: concealed)
            Text(dragPreviewTitle)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: 200, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.opaqueSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
        )
        .padding(2)
    }

    @ViewBuilder
    private func dragPreviewLeading(concealed: Bool) -> some View {
        if concealed {
            Image(systemName: "lock.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
        } else if item.type == .color, let swatch = Color(hex: item.displayPreviewText) {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(swatch)
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.2), lineWidth: 0.5)
                )
                .frame(width: 22, height: 22)
        } else if item.type == .image, let thumb = shownThumbnail {
            Image(nsImage: thumb.image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 24, height: 24)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        } else {
            Image(systemName: item.type.presentation.symbolName)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
        }
    }

    private var dragPreviewSummary: String {
        if let title = item.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }
        let flattened = item.displayPreviewText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty }) ?? ""
        return flattened.isEmpty ? item.type.presentation.label : flattened
    }

    func buildNativeDragSession(origin: NSPoint, scale: CGFloat) -> CardDragSession? {
        let preview = compactDragPreview
        let style = CardDragPayloadBuilder.PlatterStyle(
            colorScheme: colorScheme,
            layoutDirection: layoutDirection,
            surface: surface,
            accent: accent,
            scale: scale
        )
        return actions.buildDragSession?(item, origin) { count in
            CardDragPayloadBuilder.renderPlatter(preview: preview, count: count, style: style)
        }
    }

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

    private func makePolicyResolver() -> @MainActor @Sendable () -> SealedClipLoader.Policy? {
        let localSecretShown = revealedSecret != nil || secretRevealedFromOutside
        let localNSFWShown = isNSFWRevealed || revealedFromOutside
        if let resolveDragPolicy {
            return {
                guard var policy = resolveDragPolicy() else { return nil }
                if localSecretShown { policy.requiresNonSecret = false }
                if localNSFWShown { policy.isNSFWRevealed = true }
                return policy
            }
        }
        let mayFetch = mayFetchPreview
        let currentNSFWMode = nsfwMode
        return {
            guard mayFetch() else { return nil }
            return SealedClipLoader.Policy(
                lockedCollectionIDs: LockedCollections.current(),
                requiresNonSecret: !localSecretShown,
                nsfwMode: currentNSFWMode,
                isNSFWRevealed: localNSFWShown,
                rejectsCredentials: true
            )
        }
    }

    private func makeLazyLoader() -> @Sendable () async -> Data? {
        let itemID = item.id
        let container = item.modelContext?.container
        let policyResolver = makePolicyResolver()
        if let container {
            return {
                guard let policy = await MainActor.run(body: policyResolver) else { return nil }
                return await SealedClipLoader.load(itemID: itemID, container: container, policy: policy)?.payload
            }
        }
        // Unpersisted in-memory item (used by unit tests): capture immutable Sendable fields and re-check live policy
        // at fulfillment time.
        let sealedCiphertext = item.blob?.encryptedData
        let sealedNonce = item.blob?.nonceData
        let sealedAAD = item.blob?.associatedData
        let previewFallback: Data? = item.type != .image && !item.displayPreviewText.isEmpty
            ? Data(item.displayPreviewText.utf8) : nil
        let expiry = item.timedExpiry
        let collectionID = item.collectionID
        let sensitivityRaw = item.sensitivityRaw
        let isKeptConcealed = item.sensitivityRaw != nil && item.isKeptConcealedCopy
        let isNSFW = item.isNSFW
        let isAlwaysCovered = item.isAlwaysCovered
        return {
            guard let policy = await MainActor.run(body: policyResolver) else { return nil }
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

    private func registerText(on provider: NSItemProvider) {
        let loader = makeLazyLoader()
        // Register native NSURL / NSString classes lazily so macOS SwiftUI bridges them as real pasteboard URL/string
        // items (never file promises, #469) with zero bytes decrypted at drag start.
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

    private func registerImage(on provider: NSItemProvider) {
        guard let storedMime = item.blob?.mimeType ?? item.mimeType else { return }
        let stripMetadata = AppDefaults.store.value(for: Setting.stripMetadataOnDragOut)
        let exportMime = ImageDownsampler.dragExportFileUTI(storedUTI: storedMime, stripMetadata: stripMetadata)
        let loader = makeLazyLoader()
        let itemID = item.id
        let identifiers = DragTypes.imageIdentifiers(storedUTI: exportMime)
        let canonicalStored = switch exportMime {
        case "public.gif": UTType.gif.identifier
        case "public.webp": "org.webmproject.webp"
        default: exportMime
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
                let name = DragFile.fileName(
                    title: item.customTitle, date: item.timestamp,
                    fileExtension: ImageExport.fileExtension(forUTI: exportMime)
                )
                let request = FileRegistration(
                    type: identifier, name: name, itemID: itemID, storedUTI: storedMime, stripMetadata: stripMetadata
                )
                registerFile(on: provider, request: request, loader: loader)
            } else {
                provider.registerDataRepresentation(forTypeIdentifier: identifier, visibility: .all) { completion in
                    Task.detached(priority: .userInitiated) {
                        guard let rawData = await loader(), !rawData.isEmpty else {
                            completion(nil, CocoaError(.fileReadNoPermission))
                            return
                        }
                        guard let exported = await MediaDecoding.current.dragExportPicture(
                            from: rawData, storedUTI: storedMime, stripMetadata: stripMetadata
                        ) else {
                            completion(nil, CocoaError(.fileReadCorruptFile))
                            return
                        }
                        let imageData = exported.data
                        if isRenderedSVG {
                            let png = await MediaDecoding.current.svgThumbnailPNG(from: imageData, maxPixel: 1024)
                            completion(png, png == nil ? CocoaError(.fileReadCorruptFile) : nil)
                        } else if isStoredForm {
                            completion(imageData, nil)
                        } else {
                            let png = await MediaDecoding.current.boundedPNG(
                                from: imageData, maxPixel: Self.maxFallbackPNGPixel
                            )
                            completion(png, png == nil ? CocoaError(.fileReadCorruptFile) : nil)
                        }
                    }
                    return nil
                }
            }
        }
    }

    private struct FileRegistration {
        let type: String
        let name: String
        let itemID: UUID
        let storedUTI: String
        let stripMetadata: Bool
    }

    private func registerFile(
        on provider: NSItemProvider,
        request: FileRegistration,
        loader: @escaping @Sendable () async -> Data?
    ) {
        provider.registerFileRepresentation(
            forTypeIdentifier: request.type, fileOptions: [], visibility: .all
        ) { completion in
            Task.detached(priority: .userInitiated) {
                guard let rawData = await loader(), !rawData.isEmpty else {
                    completion(nil, false, CocoaError(.fileReadNoPermission))
                    return
                }
                guard let exported = await MediaDecoding.current.dragExportPicture(
                    from: rawData, storedUTI: request.storedUTI, stripMetadata: request.stripMetadata
                ) else {
                    completion(nil, false, CocoaError(.fileWriteUnknown))
                    return
                }
                let file = DragFile.write(exported.data, named: request.name, forItemID: request.itemID)
                if let file {
                    DragFile.scheduleCleanup(of: file, forItemID: request.itemID)
                }
                completion(file, false, file == nil ? CocoaError(.fileWriteUnknown) : nil)
            }
            return nil
        }
    }

    private func registerFiles(on provider: NSItemProvider) {
        // Never hand out another Mac's local filesystem paths for synced remote file clips.
        guard !item.isRemote, item.syncOrigin == nil else { return }
        let snapshotURLs = FileClip.urls(from: item.displayPreviewText)
        guard !snapshotURLs.isEmpty else { return }
        let itemID = item.id
        let container = item.modelContext?.container
        let policyResolver = makePolicyResolver()
        let expiry = item.timedExpiry
        let collectionID = item.collectionID
        let verifyURLs: @Sendable () async -> [URL]? = {
            guard let policy = await MainActor.run(body: policyResolver) else { return nil }
            if let container {
                return await SealedClipLoader.verifiedLocalFileURLs(
                    itemID: itemID, container: container, policy: policy
                )
            }
            guard expiry.map({ $0 > .now }) != false else { return nil }
            if let collectionID, policy.lockedCollectionIDs.contains(collectionID) { return nil }
            return snapshotURLs
        }
        provider.registerObject(ofClass: NSURL.self, visibility: .all) { completion in
            Task.detached(priority: .userInitiated) {
                guard let first = await verifyURLs()?.first else {
                    completion(nil, CocoaError(.fileReadNoPermission))
                    return
                }
                completion(first as NSURL, nil)
            }
            return nil
        }
        provider.registerDataRepresentation(
            forTypeIdentifier: DragTypes.filenamesPboardType, visibility: .all
        ) { completion in
            Task.detached(priority: .userInitiated) {
                guard let urls = await verifyURLs(),
                      let data = try? PropertyListSerialization.data(
                          fromPropertyList: urls.map(\.path), format: .xml, options: 0
                      ) else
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

extension View {
    func gatedDrag(
        allowed: Bool,
        itemID: UUID,
        coordinator: CardDragCoordinator?,
        makeSession: @escaping (NSPoint, CGFloat) -> CardDragSession?
    )
    -> some View {
        background {
            CardDragAnchor(
                itemID: itemID,
                coordinator: coordinator,
                isAllowed: { allowed },
                makeSession: makeSession
            )
        }
    }
}
