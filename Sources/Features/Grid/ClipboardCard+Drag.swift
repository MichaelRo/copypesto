// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Drag provider

extension ClipboardCard {
    private static let internalClipType = "\(AppIdentity.bundleID).clip-id"

    func makeItemProvider() -> NSItemProvider {
        let provider = NSItemProvider()
        if previewsAllowed, mayFetchPreview(), concealment.allowsDrag, item.timedExpiry.map({ $0 > .now }) != false {
            switch item.type {
            case .text, .code, .url, .color: registerText(on: provider)
            case .image: registerImage(on: provider)
            case .file: registerFiles(on: provider)
            }
        }
        // Only register the internal own-process clip id when no content representation was added (a locked, covered,
        // or expired card dragged to a collection chip): macOS SwiftUI's drag bridge ignores `.ownProcess` and wraps
        // custom data UTIs in an `NSFilePromiseProvider` ahead of text, causing apps like Notes to drop a file
        // containing the clip UUID instead of text.
        if provider.registeredTypeIdentifiers.isEmpty {
            let clipID = item.id.uuidString
            provider.registerDataRepresentation(
                forTypeIdentifier: Self.internalClipType, visibility: .ownProcess
            ) { done in
                done(Data(clipID.utf8), nil)
                return nil
            }
        }
        return provider
    }

    static func offersFileRepresentation(for item: ClipboardItem) -> Bool {
        item.sensitivityRaw == nil && !item.isNSFW
    }

    private func registerText(on provider: NSItemProvider) {
        guard let text = ClipText.full(of: item) else { return }
        // A URL is offered as a URL first so browsers and link fields treat it as a hyperlink.
        if item.type == .url, let url = URL(string: text) {
            provider.registerObject(url as NSURL, visibility: .all)
        }
        // Register `NSString` directly so macOS bridges plain text as a string pasteboard item, never a file promise.
        provider.registerObject(text as NSString, visibility: .all)
    }

    private func registerImage(on provider: NSItemProvider) {
        guard let blob = item.blob, let imageData = blob.decryptedData() else { return }
        let identifiers = DragTypes.imageIdentifiers(storedUTI: blob.mimeType)
        let canonicalStored = blob.mimeType == "public.gif" ? UTType.gif.identifier : blob.mimeType
        let offersFile = Self.offersFileRepresentation(for: item)
        if offersFile {
            provider.suggestedName = ImageExport.baseName(
                title: item.customTitle, date: item.timestamp, untitledPrefix: "Pesto picture"
            )
        }
        for identifier in identifiers {
            let isStoredForm = identifier != UTType.png.identifier || canonicalStored == UTType.png.identifier
            let isRenderedSVG = identifier == UTType.png.identifier && blob.mimeType == DragTypes.svg
            if isStoredForm, offersFile {
                // Register the file under its real image UTI (never `public.file-url`, which claims binary image bytes
                // are a UTF-8 file URL and crashes SwiftUI's `PasteboardUtility.loadFileSystemItem`). Never write a
                // secret clip to disk.
                let name = DragFile.fileName(
                    title: item.customTitle, date: item.timestamp,
                    fileExtension: ImageExport.fileExtension(forUTI: blob.mimeType)
                )
                registerFile(on: provider, type: identifier, name: name, data: imageData)
            } else {
                provider.registerDataRepresentation(forTypeIdentifier: identifier, visibility: .all) { completion in
                    if isRenderedSVG {
                        Task.detached(priority: .userInitiated) {
                            await completion(
                                MediaDecoding.current.svgThumbnailPNG(from: imageData, maxPixel: 1024),
                                nil
                            )
                        }
                    } else if isStoredForm {
                        completion(imageData, nil)
                    } else {
                        Task.detached(priority: .userInitiated) {
                            await completion(MediaDecoding.current.boundedPNG(from: imageData, maxPixel: 0), nil)
                        }
                    }
                    return nil
                }
            }
        }
    }

    private func registerFile(on provider: NSItemProvider, type: String, name: String, data: Data) {
        provider.registerFileRepresentation(forTypeIdentifier: type, fileOptions: [], visibility: .all) { completion in
            let file = DragFile.write(data, named: name)
            completion(file, false, file == nil ? CocoaError(.fileWriteUnknown) : nil)
            return nil
        }
    }

    private func registerFiles(on provider: NSItemProvider) {
        let urls = FileClip.urls(from: item.displayPreviewText)
        if let first = urls.first {
            provider.registerObject(first as NSURL, visibility: .all)
        }
        if !urls.isEmpty {
            let paths = urls.map(\.path)
            if let data = try? PropertyListSerialization.data(fromPropertyList: paths, format: .xml, options: 0) {
                provider.registerDataRepresentation(
                    forTypeIdentifier: DragTypes.filenamesPboardType,
                    visibility: .all
                ) { completion in
                    completion(data, nil)
                    return nil
                }
            }
        }
    }
}
