// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import PestoCore
import Testing
import UniformTypeIdentifiers
@testable import Pesto

extension HostedGlobals {
    @Suite("ClipboardCard.makeItemProvider", .serialized)
    @MainActor
    final class ClipboardCardMakeItemProviderTests {
        private func makeEncryptedItem(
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
            return item
        }

        private func loadData(from provider: NSItemProvider, typeIdentifier: String) async throws -> Data {
            try await withCheckedThrowingContinuation { continuation in
                provider.loadDataRepresentation(forTypeIdentifier: typeIdentifier) { data, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let data {
                        continuation.resume(returning: data)
                    } else {
                        continuation.resume(throwing: CocoaError(.fileReadUnknown))
                    }
                }
            }
        }

        private func loadFile(from provider: NSItemProvider, typeIdentifier: String) async throws -> URL {
            try await withCheckedThrowingContinuation { continuation in
                provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let url {
                        continuation.resume(returning: url)
                    } else {
                        continuation.resume(throwing: CocoaError(.fileReadUnknown))
                    }
                }
            }
        }

        private func loadInPlaceFile(
            from provider: NSItemProvider, typeIdentifier: String
        ) async throws
        -> (URL, Bool) {
            try await withCheckedThrowingContinuation { continuation in
                provider.loadInPlaceFileRepresentation(forTypeIdentifier: typeIdentifier) { url, inPlace, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let url {
                        continuation.resume(returning: (url, inPlace))
                    } else {
                        continuation.resume(throwing: CocoaError(.fileReadUnknown))
                    }
                }
            }
        }

        @Test("text clip registers NSString plain text with no clip-id file promise and no fileURL")
        func whenTextClip_thenRegistersTextUTIsAndLoadsText() async throws {
            let item = try makeEncryptedItem(type: .text, text: "hello drag", customTitle: "Greeting")
            let provider = ClipboardCard(item: item).makeItemProvider()
            let clipIDType = "\(AppIdentity.bundleID).clip-id"

            #expect(provider.registeredTypeIdentifiers == [UTType.utf8PlainText.identifier])
            #expect(!provider.hasItemConformingToTypeIdentifier(clipIDType))
            #expect(!provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))
            for identifier in DragTypes.textIdentifiers {
                #expect(provider.hasItemConformingToTypeIdentifier(identifier))
            }
            #expect(provider.hasItemConformingToTypeIdentifier(UTType.data.identifier))
            let data = try await loadData(from: provider, typeIdentifier: UTType.utf8PlainText.identifier)
            #expect(String(data: data, encoding: .utf8) == "hello drag")
        }

        @Test("code and color clips register plain text only and never attach clip-id file promise")
        func whenCodeOrColorClip_thenTextUTIsLeadProvider() async throws {
            let clipIDType = "\(AppIdentity.bundleID).clip-id"
            for (kind, body) in [(ClipboardType.code, "let x = 1"), (ClipboardType.color, "#2F7A49")] {
                let item = try makeEncryptedItem(type: kind, text: body)
                let provider = ClipboardCard(item: item).makeItemProvider()
                #expect(provider.registeredTypeIdentifiers == [UTType.utf8PlainText.identifier])
                #expect(!provider.hasItemConformingToTypeIdentifier(clipIDType))
                #expect(!provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))
                let data = try await loadData(from: provider, typeIdentifier: UTType.utf8PlainText.identifier)
                #expect(String(data: data, encoding: .utf8) == body)
            }
        }

        @Test("url clip registers public.url first, then plain text, with no clip-id file promise")
        func whenURLClip_thenRegistersURL() {
            let item = ClipboardItem(
                type: .url,
                previewText: "https://copypesto.net",
                contentHash: UUID().uuidString,
                byteSize: 21,
                deviceID: "test",
                sequenceNumber: 1
            )
            let provider = ClipboardCard(item: item).makeItemProvider()
            let clipIDType = "\(AppIdentity.bundleID).clip-id"
            #expect(provider.registeredTypeIdentifiers.first == UTType.url.identifier)
            #expect(!provider.hasItemConformingToTypeIdentifier(clipIDType))
            #expect(provider.hasItemConformingToTypeIdentifier(UTType.url.identifier))
            #expect(provider.hasItemConformingToTypeIdentifier(UTType.utf8PlainText.identifier))
        }

        @Test("image clip registers real image UTI (never file-url or clip-id) and loads data and file cleanly")
        func whenImageClip_thenRegistersImageUTIs() async throws {
            let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
            let item = try makeEncryptedItem(
                type: .image,
                text: "Image",
                data: png,
                mimeType: UTType.png.identifier,
                customTitle: "Diagram"
            )
            let provider = ClipboardCard(item: item).makeItemProvider()
            let clipIDType = "\(AppIdentity.bundleID).clip-id"

            #expect(provider.registeredTypeIdentifiers == [UTType.png.identifier])
            #expect(!provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))
            #expect(!provider.hasItemConformingToTypeIdentifier(clipIDType))
            for identifier in DragTypes.imageIdentifiers(storedUTI: UTType.png.identifier) {
                #expect(provider.hasItemConformingToTypeIdentifier(identifier))
            }
            let loaded = try await loadData(from: provider, typeIdentifier: UTType.png.identifier)
            #expect(loaded == png)
            let fileURL = try await loadFile(from: provider, typeIdentifier: UTType.png.identifier)
            #expect(fileURL.pathExtension.lowercased() == "png")
            let (inPlaceURL, _) = try await loadInPlaceFile(from: provider, typeIdentifier: UTType.png.identifier)
            #expect(inPlaceURL.pathExtension.lowercased() == "png")
        }

        @Test("GIF clip registers com.compuserve.gif before public.png, never file-url, and loads GIF file cleanly")
        func whenGIFClip_thenRegistersGIFAndPNGWithoutFileURL() async throws {
            let gif = Data("GIF89a\u{01}\u{00}\u{01}\u{00}\u{00}\u{00}\u{00};".utf8)
            for storedUTI in [UTType.gif.identifier, "public.gif"] {
                let item = try makeEncryptedItem(
                    type: .image,
                    text: "GIF",
                    data: gif,
                    mimeType: storedUTI,
                    customTitle: "Wave"
                )
                let provider = ClipboardCard(item: item).makeItemProvider()
                let clipIDType = "\(AppIdentity.bundleID).clip-id"

                #expect(provider.registeredTypeIdentifiers == [UTType.gif.identifier, UTType.png.identifier])
                #expect(!provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))
                #expect(!provider.hasItemConformingToTypeIdentifier(clipIDType))
                let loaded = try await loadData(from: provider, typeIdentifier: UTType.gif.identifier)
                #expect(loaded == gif)
                let (inPlaceURL, _) = try await loadInPlaceFile(from: provider, typeIdentifier: UTType.gif.identifier)
                #expect(inPlaceURL.pathExtension.lowercased() == "gif")
            }
        }

        @Test("3-file clip registers NSFilenamesPboardType plist with all three paths and no clip-id")
        func whenThreeFileClip_thenRegistersFilenamesPlist() async throws {
            let urls = [
                URL(fileURLWithPath: "/tmp/one.txt"),
                URL(fileURLWithPath: "/tmp/two.png"),
                URL(fileURLWithPath: "/tmp/three.pdf")
            ]
            let encoded = FileClip.encode(urls)
            let item = ClipboardItem(
                type: .file,
                previewText: encoded,
                contentHash: UUID().uuidString,
                byteSize: encoded.utf8.count,
                deviceID: "test",
                sequenceNumber: 1
            )
            let provider = ClipboardCard(item: item).makeItemProvider()
            let clipIDType = "\(AppIdentity.bundleID).clip-id"

            #expect(provider.registeredTypeIdentifiers.first == UTType.fileURL.identifier)
            #expect(!provider.hasItemConformingToTypeIdentifier(clipIDType))
            #expect(provider.hasItemConformingToTypeIdentifier(DragTypes.filenamesPboardType))
            let plistData = try await loadData(from: provider, typeIdentifier: DragTypes.filenamesPboardType)
            let paths = try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String]
            #expect(paths == urls.map(\.path))
        }

        @Test("expired or locked card falls back to internal clip-id only so collection drops still work safely")
        func whenLockedOrExpiredClip_thenFallsBackToClipIDOnly() throws {
            let item = try makeEncryptedItem(type: .text, text: "private note")
            let provider = ClipboardCard(item: item, previewsAllowed: false).makeItemProvider()
            let clipIDType = "\(AppIdentity.bundleID).clip-id"

            #expect(provider.registeredTypeIdentifiers == [clipIDType])
            #expect(provider.hasItemConformingToTypeIdentifier(UTType.data.identifier))
            #expect(!provider.hasItemConformingToTypeIdentifier(UTType.utf8PlainText.identifier))

            let liveLockedProvider = ClipboardCard(item: item, mayFetchPreview: { false }).makeItemProvider()
            #expect(liveLockedProvider.registeredTypeIdentifiers == [clipIDType])
            #expect(!liveLockedProvider.hasItemConformingToTypeIdentifier(UTType.utf8PlainText.identifier))
        }

        @Test("NSFW image clip stays in-memory only and never offers a temp file representation")
        func whenNSFWImageClip_thenDoesNotOfferFileRepresentation() throws {
            let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
            let item = try makeEncryptedItem(
                type: .image,
                text: "Image",
                data: png,
                mimeType: UTType.png.identifier
            )
            item.isNSFW = true
            #expect(!ClipboardCard.offersFileRepresentation(for: item))
        }

        @Test("unrevealed secret, credential, locked collection, and remote file fall back to internal clip-id only")
        func whenProtectedOrLockedOrRemoteFile_thenExternalDragIsBlocked() throws {
            let clipIDType = DragTypes.clipIDType

            let secret = try makeEncryptedItem(type: .text, text: "sk_live_secret")
            secret.sensitivityRaw = SensitivityCategory.apiKey.rawValue
            let secretProvider = ClipboardCard(item: secret).makeItemProvider()
            #expect(secretProvider.registeredTypeIdentifiers == [clipIDType])

            let credential = try makeEncryptedItem(type: .text, text: "pw_12345")
            credential.sensitivityRaw = SensitivityCategory.credential.rawValue
            let credProvider = ClipboardCard(item: credential, secretRevealedFromOutside: true).makeItemProvider()
            #expect(credProvider.registeredTypeIdentifiers == [clipIDType])

            let lockedBoard = UUID()
            let previousLocked = AppDefaults.store.value(for: Setting.lockedCollections)
            AppDefaults.store.set(LockedCollections.encode([lockedBoard]), for: Setting.lockedCollections)
            defer { AppDefaults.store.set(previousLocked, for: Setting.lockedCollections) }
            let lockedItem = try makeEncryptedItem(type: .text, text: "inside vault")
            lockedItem.collectionID = lockedBoard
            let lockedProvider = ClipboardCard(item: lockedItem).makeItemProvider()
            #expect(lockedProvider.registeredTypeIdentifiers == [clipIDType])

            let remoteFile = ClipboardItem(
                type: .file,
                previewText: FileClip.encode([URL(fileURLWithPath: "/Users/other/secret.txt")]),
                contentHash: UUID().uuidString,
                byteSize: 28,
                deviceID: "other-mac",
                sequenceNumber: 1
            )
            remoteFile.isRemote = true
            let remoteProvider = ClipboardCard(item: remoteFile).makeItemProvider()
            #expect(remoteProvider.registeredTypeIdentifiers == [clipIDType])
        }

        @Test("lazy provider refuses delivery if History Lock activates mid-drag")
        func whenHistoryLocksMidDrag_thenLazyProviderDeliversNothing() async throws {
            let item = try makeEncryptedItem(type: .text, text: "mid-drag lock")
            let lock = LockFlag()
            let provider = ClipboardCard(item: item, mayFetchPreview: { lock.isUnlocked }).makeItemProvider()
            #expect(provider.registeredTypeIdentifiers == [UTType.utf8PlainText.identifier])

            lock.isUnlocked = false
            do {
                _ = try await loadData(from: provider, typeIdentifier: UTType.utf8PlainText.identifier)
                Issue.record("Expected lazy provider to refuse delivery after History Lock")
            } catch {
                // Expected refusal
            }
        }

        @Test("PDF clip registers com.adobe.pdf and loads PDF bytes cleanly")
        func whenPDFClip_thenRegistersPDFUTI() async throws {
            let pdf = Data("%PDF-1.4\n%%EOF".utf8)
            let item = try makeEncryptedItem(
                type: .image,
                text: "Document",
                data: pdf,
                mimeType: UTType.pdf.identifier,
                customTitle: "Invoice"
            )
            let provider = ClipboardCard(item: item).makeItemProvider()
            #expect(provider.registeredTypeIdentifiers == [UTType.pdf.identifier])
            let loaded = try await loadData(from: provider, typeIdentifier: UTType.pdf.identifier)
            #expect(loaded == pdf)
        }
    }
}

@MainActor
private final class LockFlag {
    var isUnlocked = true
}
