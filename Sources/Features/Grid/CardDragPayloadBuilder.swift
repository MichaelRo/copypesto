// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Builds `[NSDraggingItem]` with lazy `NSPasteboardItemDataProvider`s and `NSFilePromiseProvider`s (zero `$TMPDIR`
/// leaks) plus a stacked-card + accent count badge platter for single- and multi-select drags.
@MainActor
enum CardDragPayloadBuilder {
    struct Entry {
        let item: ClipboardItem
        let allowsExternal: Bool
        let offersFile: Bool
        let resolvePolicy: @MainActor @Sendable () -> SealedClipLoader.Policy?
    }

    private static let promiseQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "net.copypesto.drag.filepromise"
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .userInitiated
        return queue
    }()

    static func makeSession(
        entries: [Entry],
        previewImage: NSImage?,
        originInView: NSPoint,
        host: GridHost,
        appState: AppState?
    )
    -> CardDragSession? {
        guard !entries.isEmpty else { return nil }
        let stripMetadata = AppDefaults.store.value(for: Setting.stripMetadataOnDragOut)
        var draggingItems: [NSDraggingItem] = []
        var retained: [AnyObject] = []
        let platterSize = previewImage?.size ?? NSSize(width: 188, height: 42)
        let frame = NSRect(
            x: originInView.x - platterSize.width / 2,
            y: originInView.y - platterSize.height / 2,
            width: platterSize.width,
            height: platterSize.height
        )

        for (index, entry) in entries.enumerated() {
            let (writer, retainer) = makeWriter(for: entry, stripMetadata: stripMetadata)
            retained.append(contentsOf: retainer)
            let dragItem = NSDraggingItem(pasteboardWriter: writer)
            // Only the lead item carries the stacked platter visual so N items move as one clean badge.
            let visual: Any? = index == 0 ? previewImage : nil
            dragItem.setDraggingFrame(frame, contents: visual)
            draggingItems.append(dragItem)
        }

        return CardDragSession(
            items: draggingItems,
            draggedIDs: entries.map(\.item.id),
            host: host,
            appState: appState,
            retainedProviders: retained
        )
    }

    static func renderPlatter<Preview: View>(
        preview: Preview,
        count: Int,
        accent: Color,
        scale: CGFloat
    )
    -> NSImage? {
        let view = ZStack(alignment: .topTrailing) {
            if count > 1 {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.opaqueSurface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
                    )
                    .offset(x: 5, y: 5)
            }
            preview
            if count > 1 {
                Text("\(count)")
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(accent))
                    .overlay(Capsule().strokeBorder(Color.opaqueSurface, lineWidth: 1.5))
                    .offset(x: 6, y: -6)
            }
        }
        .padding(8)
        let renderer = ImageRenderer(content: view)
        renderer.scale = max(scale, 1)
        return renderer.nsImage
    }

    private static func makeWriter(
        for entry: Entry, stripMetadata: Bool
    )
    -> (any NSPasteboardWriting, [AnyObject]) {
        let item = entry.item
        if entry.allowsExternal, item.type == .image, entry.offersFile,
           let storedUTI = item.blob?.mimeType ?? item.mimeType
        {
            let exportUTI = ImageDownsampler.dragExportFileUTI(storedUTI: storedUTI, stripMetadata: stripMetadata)
            let delegate = ImagePromiseDelegate(
                itemID: item.id,
                container: item.modelContext?.container,
                storedUTI: storedUTI,
                stripMetadata: stripMetadata,
                fileName: DragFile.fileName(
                    title: item.customTitle,
                    date: item.timestamp,
                    fileExtension: ImageExport.fileExtension(forUTI: exportUTI)
                ),
                resolvePolicy: entry.resolvePolicy
            )
            let provider = ClipFilePromiseProvider(
                itemID: item.id, fileType: exportUTI, delegate: delegate
            )
            return (provider, [delegate])
        }

        let pasteboardItem = NSPasteboardItem()
        let provider = LazyDataProvider(entry: entry, stripMetadata: stripMetadata)
        let types = provider.pasteboardTypes
        pasteboardItem.setDataProvider(provider, forTypes: types)
        return (pasteboardItem, [provider])
    }

    private final class ClipFilePromiseProvider: NSFilePromiseProvider {
        private let itemID: UUID

        init(itemID: UUID, fileType: String, delegate: any NSFilePromiseProviderDelegate) {
            self.itemID = itemID
            super.init(fileType: fileType, delegate: delegate)
        }

        override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
            var types = super.writableTypes(for: pasteboard)
            let ownType = NSPasteboard.PasteboardType(DragTypes.clipIDType)
            if !types.contains(ownType) { types.append(ownType) }
            return types
        }

        override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
            if type.rawValue == DragTypes.clipIDType {
                return Data(itemID.uuidString.utf8)
            }
            return super.pasteboardPropertyList(forType: type)
        }
    }

    private final class ImagePromiseDelegate: NSObject, NSFilePromiseProviderDelegate {
        let itemID: UUID
        let container: ModelContainer?
        let storedUTI: String
        let stripMetadata: Bool
        let fileName: String
        let resolvePolicy: @MainActor @Sendable () -> SealedClipLoader.Policy?

        init(
            itemID: UUID,
            container: ModelContainer?,
            storedUTI: String,
            stripMetadata: Bool,
            fileName: String,
            resolvePolicy: @escaping @MainActor @Sendable () -> SealedClipLoader.Policy?
        ) {
            self.itemID = itemID
            self.container = container
            self.storedUTI = storedUTI
            self.stripMetadata = stripMetadata
            self.fileName = fileName
            self.resolvePolicy = resolvePolicy
        }

        func operationQueue(for _: NSFilePromiseProvider) -> OperationQueue {
            CardDragPayloadBuilder.promiseQueue
        }

        func filePromiseProvider(_: NSFilePromiseProvider, fileNameForType _: String) -> String {
            fileName
        }

        func filePromiseProvider(
            _: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping (any Error?) -> Void
        ) {
            let itemID = itemID
            let container = container
            let storedUTI = storedUTI
            let stripMetadata = stripMetadata
            let resolvePolicy = resolvePolicy
            nonisolated(unsafe) let finish = completionHandler
            Task.detached(priority: .userInitiated) {
                guard let container,
                      let policy = await MainActor.run(body: resolvePolicy),
                      let loaded = await SealedClipLoader.load(
                          itemID: itemID, container: container, policy: policy
                      ),
                      !loaded.payload.isEmpty else
                {
                    finish(CocoaError(.fileReadNoPermission))
                    return
                }
                let exported = ImageDownsampler.dragExportPicture(
                    from: loaded.payload, storedUTI: storedUTI, stripMetadata: stripMetadata
                )
                do {
                    try exported.data.write(to: url, options: .atomic)
                    finish(nil)
                } catch {
                    finish(error)
                }
            }
        }
    }

    private final class LazyDataProvider: NSObject, NSPasteboardItemDataProvider {
        let itemID: UUID
        let itemType: ClipboardType
        let container: ModelContainer?
        let storedUTI: String?
        let allowsExternal: Bool
        let stripMetadata: Bool
        let isRemoteFile: Bool
        let resolvePolicy: @MainActor @Sendable () -> SealedClipLoader.Policy?

        init(entry: Entry, stripMetadata: Bool) {
            itemID = entry.item.id
            itemType = entry.item.type
            container = entry.item.modelContext?.container
            storedUTI = entry.item.blob?.mimeType ?? entry.item.mimeType
            allowsExternal = entry.allowsExternal
            self.stripMetadata = stripMetadata
            isRemoteFile = entry.item.isRemote || entry.item.syncOrigin != nil
            resolvePolicy = entry.resolvePolicy
        }

        var pasteboardTypes: [NSPasteboard.PasteboardType] {
            let ownType = NSPasteboard.PasteboardType(DragTypes.clipIDType)
            guard allowsExternal else { return [ownType] }
            switch itemType {
            case .url:
                return [.URL, .string, ownType]
            case .text, .code, .color:
                return [.string, ownType]
            case .file:
                guard !isRemoteFile else { return [ownType] }
                return [.fileURL, NSPasteboard.PasteboardType(DragTypes.filenamesPboardType), ownType]
            case .image:
                guard let storedUTI else { return [ownType] }
                let exportUTI = ImageDownsampler.dragExportFileUTI(storedUTI: storedUTI, stripMetadata: stripMetadata)
                return DragTypes.imageIdentifiers(storedUTI: exportUTI).map { NSPasteboard.PasteboardType($0) }
                    + [ownType]
            }
        }

        func pasteboard(
            _: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType
        ) {
            if type.rawValue == DragTypes.clipIDType {
                item.setData(Data(itemID.uuidString.utf8), forType: type)
                return
            }
            guard allowsExternal, let container else { return }
            let request = LazyPayloadRequest(
                id: itemID, kind: itemType, storedUTI: storedUTI, stripMetadata: stripMetadata,
                typeRaw: type.rawValue, container: container
            )
            let policyResolver = resolvePolicy
            let payload: ResolvedDragPayload? = MainActor.assumeIsolated {
                guard let policy = policyResolver() else { return nil }
                return Self.resolveSynchronously(request, policy: policy)
            }
            switch payload {
            case let .string(text):
                item.setString(text, forType: type)
            case let .data(bytes):
                item.setData(bytes, forType: type)
            case nil:
                break
            }
        }

        @MainActor
        private static func resolveSynchronously(
            _ request: LazyPayloadRequest, policy: SealedClipLoader.Policy
        )
        -> ResolvedDragPayload? {
            guard let record = fetchAuthorizedRecord(
                id: request.id, in: request.container, policy: policy
            ) else { return nil }
            switch request.kind {
            case .text, .code, .color, .url:
                return resolveText(record, typeRaw: request.typeRaw)
            case .file:
                return resolveFiles(record, typeRaw: request.typeRaw)
            case .image:
                return resolveImage(
                    record, storedUTI: request.storedUTI, stripMetadata: request.stripMetadata, typeRaw: request.typeRaw
                )
            }
        }

        @MainActor
        private static func fetchAuthorizedRecord(
            id: UUID, in container: ModelContainer, policy: SealedClipLoader.Policy
        )
        -> ClipboardItem? {
            let context = ModelContext(container)
            var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            guard let record = try? context.fetch(descriptor).first,
                  !record.isDeleted,
                  !record.analysisPending,
                  record.timedExpiry.map({ $0 > .now }) != false else { return nil }
            if let collectionID = record.collectionID, policy.lockedCollectionIDs.contains(collectionID) { return nil }
            if policy.rejectsCredentials, record.sensitivityRaw != nil, record.isKeptConcealedCopy { return nil }
            if policy.requiresNonSecret, record.sensitivityRaw != nil { return nil }
            let covered = record.isAlwaysCovered || (record.isNSFW && policy.nsfwMode.detectsContent)
            return covered && !policy.isNSFWRevealed ? nil : record
        }

        @MainActor
        private static func resolveText(_ record: ClipboardItem, typeRaw: String) -> ResolvedDragPayload? {
            guard let text = record.blob?.decryptedData().flatMap({ String(data: $0, encoding: .utf8) })
                ?? (record.displayPreviewText.isEmpty ? nil : record.displayPreviewText),
                !text.isEmpty else { return nil }
            if typeRaw == NSPasteboard.PasteboardType.URL.rawValue {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let url = URL(string: trimmed), url.scheme != nil else { return nil }
                return .string(url.absoluteString)
            }
            return .string(text)
        }

        @MainActor
        private static func resolveFiles(_ record: ClipboardItem, typeRaw: String) -> ResolvedDragPayload? {
            guard !record.isRemote, record.syncOrigin == nil else { return nil }
            let urls = FileClip.urls(from: record.displayPreviewText)
            guard !urls.isEmpty else { return nil }
            if typeRaw == NSPasteboard.PasteboardType.fileURL.rawValue, let first = urls.first {
                return .string(first.absoluteString)
            }
            if typeRaw == DragTypes.filenamesPboardType,
               let data = try? PropertyListSerialization.data(
                   fromPropertyList: urls.map(\.path), format: .xml, options: 0
               )
            {
                return .data(data)
            }
            return nil
        }

        @MainActor
        private static func resolveImage(
            _ record: ClipboardItem, storedUTI: String?, stripMetadata: Bool, typeRaw: String
        )
        -> ResolvedDragPayload? {
            guard let rawData = record.blob?.decryptedData(), !rawData.isEmpty, let storedUTI else { return nil }
            let exported = ImageDownsampler.dragExportPicture(
                from: rawData, storedUTI: storedUTI, stripMetadata: stripMetadata
            )
            if typeRaw == UTType.png.identifier, exported.uti != UTType.png.identifier {
                guard let rep = NSImage(data: exported.data)?.tiffRepresentation
                    .flatMap(NSBitmapImageRep.init(data:)),
                    let png = rep.representation(using: .png, properties: [:]) else { return nil }
                return .data(png)
            }
            return .data(exported.data)
        }
    }
}

private struct LazyPayloadRequest {
    let id: UUID
    let kind: ClipboardType
    let storedUTI: String?
    let stripMetadata: Bool
    let typeRaw: String
    let container: ModelContainer
}

private enum ResolvedDragPayload {
    case string(String)
    case data(Data)
}
