// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import PestoCore
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import Pesto

extension HostedGlobals {
    @Suite("CardDragPayloadBuilder & ClipboardCard drag policy", .serialized)
    @MainActor
    final class ClipboardCardMakeItemProviderTests {
        private func makeEncryptedItem(
            in container: ModelContainer,
            type: ClipboardType,
            text: String,
            data: Data? = nil,
            mimeType: String = "public.utf8-plain-text",
            customTitle: String? = nil
        ) throws
        -> ClipboardItem {
            let payload = data ?? Data(text.utf8)
            let item = ClipboardItem(
                type: type,
                previewText: text,
                contentHash: UUID().uuidString,
                byteSize: payload.count,
                deviceID: "test",
                sequenceNumber: 1
            )
            item.customTitle = customTitle
            let aad = BlobEncryption.associatedData(itemID: item.id, field: .blob)
            let sealed = try BlobEncryption().encrypt(payload, associatedData: aad)
            let blob = ClipboardBlob(
                encryptedData: sealed.ciphertext,
                nonceData: sealed.nonce,
                mimeType: mimeType
            )
            blob.aadBound = true
            item.blob = blob
            container.mainContext.insert(item)
            try container.mainContext.save()
            return item
        }

        private func openPolicy() -> @MainActor @Sendable () -> SealedClipLoader.Policy? {
            { SealedClipLoader.Policy(lockedCollectionIDs: []) }
        }

        private func writeToTempPasteboard(_ writer: any NSPasteboardWriting) -> NSPasteboard {
            let pb = NSPasteboard.withUniqueName()
            pb.clearContents()
            pb.writeObjects([writer])
            return pb
        }

        @Test("text, code, and color clips fulfill UTF-8 text and sentinel clip-id without file-url")
        func whenTextCodeOrColorClip_thenFulfillsPlainText() throws {
            let container = try ModelContainerSetup.makeInMemory()
            let clipIDType = NSPasteboard.PasteboardType(DragTypes.clipIDType)
            for (kind, body) in [
                (ClipboardType.text, "hello drag"),
                (ClipboardType.code, "let x = 1"),
                (ClipboardType.color, "#2F7A49")
            ] {
                let item = try makeEncryptedItem(in: container, type: kind, text: body)
                let session = try #require(CardDragPayloadBuilder.makeSession(
                    entries: [.init(item: item, allowsExternal: true, offersFile: false, resolvePolicy: openPolicy())],
                    previewImage: nil, originInView: .zero, host: .shelf, appState: nil
                ))
                let writer = try #require(session.items.first?.item as? NSPasteboardItem)
                #expect(writer.types.contains(.string))
                #expect(writer.types.contains(clipIDType))
                #expect(!writer.types.contains(.fileURL))
                let pb = writeToTempPasteboard(writer)
                defer { pb.releaseGlobally() }
                #expect(pb.string(forType: .string) == body)
                #expect(pb.data(forType: clipIDType) == Data([1]))
            }
        }

        @Test("url clip registers public.url and plain text and fulfills both")
        func whenURLClip_thenRegistersAndFulfillsURL() throws {
            let container = try ModelContainerSetup.makeInMemory()
            let item = try makeEncryptedItem(in: container, type: .url, text: "https://copypesto.net")
            let session = try #require(CardDragPayloadBuilder.makeSession(
                entries: [.init(item: item, allowsExternal: true, offersFile: false, resolvePolicy: openPolicy())],
                previewImage: nil, originInView: .zero, host: .shelf, appState: nil
            ))
            let writer = try #require(session.items.first?.item as? NSPasteboardItem)
            #expect(writer.types.contains(.URL))
            #expect(writer.types.contains(.string))
            let pb = writeToTempPasteboard(writer)
            defer { pb.releaseGlobally() }
            #expect(pb.string(forType: .URL) == "https://copypesto.net")
            #expect(pb.string(forType: .string) == "https://copypesto.net")
        }

        @Test("image and GIF clips use NSFilePromiseProvider with clip-id sentinel when file export is allowed")
        func whenImageOrGIFClip_thenUsesFilePromiseProvider() throws {
            let container = try ModelContainerSetup.makeInMemory()
            let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
            let gif = Data("GIF89a\u{01}\u{00}\u{01}\u{00}\u{00}\u{00}\u{00};".utf8)
            let clipIDType = NSPasteboard.PasteboardType(DragTypes.clipIDType)

            for (bytes, uti, expectedFileType) in [
                (png, UTType.png.identifier, UTType.png.identifier),
                (gif, UTType.gif.identifier, UTType.gif.identifier),
                (gif, "public.gif", UTType.gif.identifier)
            ] {
                let item = try makeEncryptedItem(
                    in: container, type: .image, text: "Media", data: bytes, mimeType: uti, customTitle: "Diagram"
                )
                let session = try #require(CardDragPayloadBuilder.makeSession(
                    entries: [.init(item: item, allowsExternal: true, offersFile: true, resolvePolicy: openPolicy())],
                    previewImage: nil, originInView: .zero, host: .shelf, appState: nil
                ))
                let promise = try #require(session.items.first?.item as? NSFilePromiseProvider)
                #expect(promise.fileType == expectedFileType)
                let pb = NSPasteboard.withUniqueName()
                defer { pb.releaseGlobally() }
                #expect(promise.writableTypes(for: pb).contains(clipIDType))
            }
        }

        @Test("3-file clip registers fileURL and filenames plist and skips remote files")
        func whenThreeFileClip_thenFulfillsLocalFilesAndBlocksRemote() throws {
            let container = try ModelContainerSetup.makeInMemory()
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("pesto-test-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }
            let urls = ["one.txt", "two.png", "three.pdf"].map { tempDir.appendingPathComponent($0) }
            for url in urls {
                try Data("ok".utf8).write(to: url)
            }

            let encoded = FileClip.encode(urls)
            let item = try makeEncryptedItem(in: container, type: .file, text: encoded)
            let session = try #require(CardDragPayloadBuilder.makeSession(
                entries: [.init(item: item, allowsExternal: true, offersFile: false, resolvePolicy: openPolicy())],
                previewImage: nil, originInView: .zero, host: .shelf, appState: nil
            ))
            let writer = try #require(session.items.first?.item as? NSPasteboardItem)
            let filenamesType = NSPasteboard.PasteboardType(DragTypes.filenamesPboardType)
            #expect(writer.types.contains(.fileURL))
            #expect(writer.types.contains(filenamesType))

            let pb = writeToTempPasteboard(writer)
            defer { pb.releaseGlobally() }
            let plistData = try #require(pb.data(forType: filenamesType))
            let paths = try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String]
            #expect(paths == urls.map { $0.standardizedFileURL.resolvingSymlinksInPath().path })

            let remote = ClipboardItem(
                type: .file, previewText: encoded, contentHash: UUID().uuidString,
                byteSize: encoded.utf8.count, deviceID: "other-mac", sequenceNumber: 2
            )
            remote.isRemote = true
            let remoteSession = try #require(CardDragPayloadBuilder.makeSession(
                entries: [.init(item: remote, allowsExternal: true, offersFile: false, resolvePolicy: openPolicy())],
                previewImage: nil, originInView: .zero, host: .shelf, appState: nil
            ))
            let remoteWriter = try #require(remoteSession.items.first?.item as? NSPasteboardItem)
            #expect(remoteWriter.types == [NSPasteboard.PasteboardType(DragTypes.clipIDType)])
        }

        @Test("NSFW image clip stays in-memory only and never offers a file promise")
        func whenNSFWImageClip_thenDoesNotOfferFileRepresentation() throws {
            let container = try ModelContainerSetup.makeInMemory()
            let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
            let item = try makeEncryptedItem(
                in: container,
                type: .image,
                text: "Image",
                data: png,
                mimeType: UTType.png.identifier
            )
            item.isNSFW = true
            #expect(!ClipboardCard.offersFileRepresentation(for: item))

            let session = try #require(CardDragPayloadBuilder.makeSession(
                entries: [.init(
                    item: item,
                    allowsExternal: true,
                    offersFile: ClipboardCard.offersFileRepresentation(for: item),
                    resolvePolicy: openPolicy()
                )],
                previewImage: nil, originInView: .zero, host: .shelf, appState: nil
            ))
            #expect(session.items.first?.item is NSPasteboardItem)
            #expect(!(session.items.first?.item is NSFilePromiseProvider))
        }

        @Test("unrevealed secret, credential, and locked card block external drag via CardConcealment")
        func whenProtectedOrCredential_thenAllowsExternalDragIsFalse() throws {
            let container = try ModelContainerSetup.makeInMemory()
            let secret = try makeEncryptedItem(in: container, type: .text, text: "sk_live_secret")
            secret.sensitivityRaw = SensitivityCategory.apiKey.rawValue
            #expect(!ClipboardCard(item: secret).concealment.allowsExternalDrag)

            let credential = try makeEncryptedItem(in: container, type: .text, text: "pw_12345")
            credential.sensitivityRaw = SensitivityCategory.credential.rawValue
            #expect(!ClipboardCard(item: credential, secretRevealedFromOutside: true).concealment.allowsExternalDrag)
        }

        @Test("PDF clip fulfills PDF bytes cleanly")
        func whenPDFClip_thenFulfillsPDF() throws {
            let container = try ModelContainerSetup.makeInMemory()
            let pdf = Data("%PDF-1.4\n%%EOF".utf8)
            let item = try makeEncryptedItem(
                in: container, type: .image, text: "Document", data: pdf,
                mimeType: UTType.pdf.identifier, customTitle: "Invoice"
            )
            let session = try #require(CardDragPayloadBuilder.makeSession(
                entries: [.init(item: item, allowsExternal: true, offersFile: false, resolvePolicy: openPolicy())],
                previewImage: nil, originInView: .zero, host: .shelf, appState: nil
            ))
            let writer = try #require(session.items.first?.item as? NSPasteboardItem)
            let pb = writeToTempPasteboard(writer)
            defer { pb.releaseGlobally() }
            #expect(pb.data(forType: .pdf) == pdf)
        }
    }
}
