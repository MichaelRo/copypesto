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

    struct PlatterStyle {
        let colorScheme: ColorScheme
        let layoutDirection: LayoutDirection
        let surface: Color
        let accent: Color
        let accentLabel: Color
        let scale: CGFloat
    }

    /// Fixed 1-byte marker for `DragTypes.clipIDType` on macOS: internal drop targets read `appState.draggingItemIDs`
    /// directly, so Pesto never exposes persistent clip UUIDs on the global macOS drag pasteboard.
    private nonisolated static let internalDragMarker = Data([1])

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
            let (writers, retainer) = makeWriters(for: entry, stripMetadata: stripMetadata)
            retained.append(contentsOf: retainer)
            for (writerIndex, writer) in writers.enumerated() {
                let dragItem = NSDraggingItem(pasteboardWriter: writer)
                // Only the lead item carries the stacked platter visual so N items move as one clean badge.
                let visual: Any? = (index == 0 && writerIndex == 0) ? previewImage : nil
                dragItem.setDraggingFrame(frame, contents: visual)
                draggingItems.append(dragItem)
            }
        }

        return CardDragSession(
            items: draggingItems,
            draggedIDs: entries.map(\.item.id),
            host: host,
            allowsExternal: entries.contains(where: \.allowsExternal),
            appState: appState,
            retainedProviders: retained
        )
    }

    static func renderPlatter<Preview: View>(
        preview: Preview,
        count: Int,
        style: PlatterStyle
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
                    .foregroundStyle(style.accentLabel)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(style.accent))
                    .overlay(Capsule().strokeBorder(Color.opaqueSurface, lineWidth: 1.5))
                    .offset(x: 6, y: -6)
            }
        }
        .padding(8)
        .environment(\.colorScheme, style.colorScheme)
        .environment(\.layoutDirection, style.layoutDirection)
        .environment(\.pestoSurface, style.surface)
        .environment(\.pestoAccent, style.accent)
        .environment(\.pestoAccentLabel, style.accentLabel)
        let renderer = ImageRenderer(content: view)
        renderer.scale = max(style.scale, 1)
        return renderer.nsImage
    }

    private static func makeWriters(
        for entry: Entry, stripMetadata: Bool
    )
    -> ([any NSPasteboardWriting], [AnyObject]) {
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
            let provider = ClipFilePromiseProvider(fileType: exportUTI, delegate: delegate)
            // `NSFilePromiseProvider.delegate` is weak in AppKit; store the delegate on the provider's built-in strong
            // `userInfo` property so it stays alive across async external Finder/Mail drops after `CardDragSession`
            // ends. `ImagePromiseDelegate` holds no reference back to the provider (no retain cycle).
            provider.userInfo = delegate
            return ([provider], [delegate])
        }

        if entry.allowsExternal, item.type == .file, !item.isRemote, item.syncOrigin == nil {
            let fileCount = max(1, FileClip.urls(from: item.displayPreviewText).count)
            var writers: [any NSPasteboardWriting] = []
            var retainers: [AnyObject] = []
            for fileIndex in 0..<fileCount {
                let pasteboardItem = NSPasteboardItem()
                let provider = LazyDataProvider(
                    entry: entry, stripMetadata: stripMetadata, fileIndex: fileIndex, includesOwnType: fileIndex == 0
                )
                pasteboardItem.setDataProvider(provider, forTypes: provider.pasteboardTypes)
                writers.append(pasteboardItem)
                retainers.append(provider)
            }
            return (writers, retainers)
        }

        let pasteboardItem = NSPasteboardItem()
        let provider = LazyDataProvider(entry: entry, stripMetadata: stripMetadata)
        let types = provider.pasteboardTypes
        pasteboardItem.setDataProvider(provider, forTypes: types)
        return ([pasteboardItem], [provider])
    }

    private final class ClipFilePromiseProvider: NSFilePromiseProvider {
        override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
            var types = super.writableTypes(for: pasteboard)
            let ownType = NSPasteboard.PasteboardType(DragTypes.clipIDType)
            if !types.contains(ownType) { types.append(ownType) }
            return types
        }

        override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
            if type.rawValue == DragTypes.clipIDType {
                return CardDragPayloadBuilder.internalDragMarker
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
            // AppKit's NSFilePromiseProviderDelegate completionHandler is Objective-C non-Sendable but safe to invoke
            // once from any thread when the async file write completes.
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
                // All macOS ImageIO metadata stripping runs inside sandboxed PestoImageDecoder.xpc (ADR 0019) and
                // fails closed if the helper or stripping fails.
                guard let exported = await MediaDecoding.current.dragExportPicture(
                    from: loaded.payload, storedUTI: storedUTI, stripMetadata: stripMetadata
                ) else {
                    finish(CocoaError(.fileWriteUnknown))
                    return
                }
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
        let fileIndex: Int
        let includesOwnType: Bool
        let resolvePolicy: @MainActor @Sendable () -> SealedClipLoader.Policy?

        init(entry: Entry, stripMetadata: Bool, fileIndex: Int = 0, includesOwnType: Bool = true) {
            itemID = entry.item.id
            itemType = entry.item.type
            container = entry.item.modelContext?.container
            storedUTI = entry.item.blob?.mimeType ?? entry.item.mimeType
            allowsExternal = entry.allowsExternal
            self.stripMetadata = stripMetadata
            isRemoteFile = entry.item.isRemote || entry.item.syncOrigin != nil
            self.fileIndex = fileIndex
            self.includesOwnType = includesOwnType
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
                return includesOwnType ? [.fileURL, ownType] : [.fileURL]
            case .image:
                // In-memory-only images (e.g. revealed secret/NSFW pictures) never run unsandboxed ImageIO on the main
                // process (ADR 0019). When `stripMetadata` is on, fail closed for synchronous in-memory image delivery
                // rather than handing out unstripped pixels; otherwise serve only the stored UTI bytes verbatim.
                guard !stripMetadata, let storedUTI else { return [ownType] }
                let canonical = ImageDownsampler.dragExportFileUTI(storedUTI: storedUTI, stripMetadata: false)
                return [NSPasteboard.PasteboardType(canonical), ownType]
            }
        }

        /// AppKit invokes `NSPasteboardItemDataProvider` synchronously on the main thread at drop time.
        func pasteboard(
            _: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType
        ) {
            if type.rawValue == DragTypes.clipIDType {
                item.setData(CardDragPayloadBuilder.internalDragMarker, forType: type)
                return
            }
            guard allowsExternal, let container else { return }
            let request = LazyPayloadRequest(
                id: itemID, kind: itemType, storedUTI: storedUTI, stripMetadata: stripMetadata,
                fileIndex: fileIndex, typeRaw: type.rawValue, container: container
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

        private static func resolveSynchronously(
            _ request: LazyPayloadRequest, policy: SealedClipLoader.Policy
        )
        -> ResolvedDragPayload? {
            switch request.kind {
            case .file:
                guard let urls = SealedClipLoader.verifiedLocalFileURLsSynchronously(
                    itemID: request.id, container: request.container, policy: policy
                ), request.fileIndex < urls.count else { return nil }
                if request.typeRaw == NSPasteboard.PasteboardType.fileURL.rawValue {
                    return .string(urls[request.fileIndex].absoluteString)
                }
                return nil

            case .text, .code, .color, .url:
                guard let loaded = SealedClipLoader.loadSynchronously(
                    itemID: request.id, container: request.container, policy: policy
                ), let text = String(data: loaded.payload, encoding: .utf8), !text.isEmpty else { return nil }
                if request.typeRaw == NSPasteboard.PasteboardType.URL.rawValue {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let url = URL(string: trimmed), url.scheme != nil else { return nil }
                    return .string(url.absoluteString)
                }
                return .string(text)

            case .image:
                guard !request.stripMetadata,
                      let loaded = SealedClipLoader.loadSynchronously(
                          itemID: request.id, container: request.container, policy: policy
                      ), !loaded.payload.isEmpty else { return nil }
                return .data(loaded.payload)
            }
        }
    }
}

private struct LazyPayloadRequest {
    let id: UUID
    let kind: ClipboardType
    let storedUTI: String?
    let stripMetadata: Bool
    let fileIndex: Int
    let typeRaw: String
    let container: ModelContainer
}

private enum ResolvedDragPayload {
    case string(String)
    case data(Data)
}
