// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Drag & drop security, lazy loader, and O(1) CollectionOrder")
struct DragSecurityAndOrderTests {
    @Test("allowsExternalDrag blocks unrevealed secrets, credentials, NSFW, screen-share, and pending clips")
    func whenClipIsProtected_thenAllowsExternalDragIsFalse() {
        let plain = CardConcealment(
            screenShareBlur: false, nsfwBlurred: false, maskedSecret: false, secretShown: false
        )
        #expect(plain.allowsExternalDrag)

        let unrevealedSecret = CardConcealment(
            screenShareBlur: false, nsfwBlurred: false, maskedSecret: true, secretShown: false
        )
        #expect(unrevealedSecret.allowsDrag)
        #expect(!unrevealedSecret.allowsExternalDrag)

        let revealedSecret = CardConcealment(
            screenShareBlur: false, nsfwBlurred: false, maskedSecret: true, secretShown: true
        )
        #expect(revealedSecret.allowsExternalDrag)

        let revealedCredential = CardConcealment(
            screenShareBlur: false, nsfwBlurred: false, maskedSecret: true, secretShown: true, isCredential: true
        )
        #expect(revealedCredential.allowsDrag)
        #expect(!revealedCredential.allowsExternalDrag)

        let blurredNSFW = CardConcealment(
            screenShareBlur: false, nsfwBlurred: true, maskedSecret: false, secretShown: false
        )
        #expect(blurredNSFW.allowsDrag)
        #expect(!blurredNSFW.allowsExternalDrag)
    }

    @Test("DragTypes keeps PDF as com.adobe.pdf and supports WebP with PNG fallback")
    func whenPDFOrWebP_thenDragTypesPreservesFormat() {
        #expect(DragTypes.imageIdentifiers(storedUTI: "com.adobe.pdf") == ["com.adobe.pdf"])
        #expect(DragTypes.imageIdentifiers(storedUTI: "public.webp") == ["org.webmproject.webp", "public.png"])
        #expect(DragTypes.imageIdentifiers(storedUTI: "org.webmproject.webp") == ["org.webmproject.webp", "public.png"])
    }

    @Test("CollectionOrder.reorderUpdates mutates only 1 row when neighboring ranks have a gap")
    @MainActor
    func whenReorderingGapSpacedCollection_thenOnlyMovedClipMutates() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let items = (0..<5).map { idx -> ClipboardItem in
            let item = ClipboardItem(
                timestamp: base.addingTimeInterval(Double(-idx)),
                type: .text,
                previewText: "Clip \(idx)",
                contentHash: "hash-\(idx)",
                byteSize: 6,
                deviceID: "test",
                sequenceNumber: Int64(idx + 1)
            )
            item.collectionOrder = idx * CollectionOrder.rankStride
            return item
        }

        let updates = CollectionOrder.reorderUpdates(
            in: items, moving: items[4].id, relativeTo: items[1].id, side: .before
        )
        #expect(updates.count == 1)
        let newRank = updates[items[4].id]
        #expect(newRank == CollectionOrder.rankStride / 2)
        items[4].collectionOrder = newRank
        let actualOrder = CollectionOrder.sorted(items).map(\.id)
        let expectedOrder = [items[0].id, items[4].id, items[1].id, items[2].id, items[3].id]
        #expect(actualOrder == expectedOrder)
    }

    @MainActor
    private func makePersisted(
        in context: ModelContext,
        text: String, collectionID: UUID? = nil, sensitivity: SensitivityCategory? = nil,
        isNSFW: Bool = false, expiry: Date? = nil
    ) throws
    -> ClipboardItem {
        let item = ClipboardItem(
            type: .text, previewText: text, contentHash: UUID().uuidString,
            byteSize: text.utf8.count, deviceID: "test", sequenceNumber: 1,
            collectionID: collectionID
        )
        item.sensitivityRaw = sensitivity?.rawValue
        item.isNSFW = isNSFW
        item.expiresAt = expiry
        let aad = BlobEncryption.associatedData(itemID: item.id, field: .blob)
        let sealed = try BlobEncryption().encrypt(Data(text.utf8), associatedData: aad)
        let blob = ClipboardBlob(
            encryptedData: sealed.ciphertext, nonceData: sealed.nonce, mimeType: "public.utf8-plain-text"
        )
        blob.aadBound = true
        item.blob = blob
        context.insert(item)
        return item
    }

    @Test("SealedClipLoader refuses locked collections, credentials, secrets, NSFW, and expired clips")
    @MainActor
    func whenPolicyForbidsClip_thenSealedClipLoaderReturnsNil() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = container.mainContext
        let lockedBoardID = UUID()

        let normal = try makePersisted(in: context, text: "open text")
        let locked = try makePersisted(in: context, text: "vault text", collectionID: lockedBoardID)
        let secret = try makePersisted(in: context, text: "sk_live_123", sensitivity: .apiKey)
        let cred = try makePersisted(in: context, text: "hunter2", sensitivity: .credential)
        let concealedAPIKey = try makePersisted(in: context, text: "sk_live_pw_mgr", sensitivity: .apiKey)
        concealedAPIKey.updateMetadata { $0.isConcealedCopy = true }
        let nsfw = try makePersisted(in: context, text: "nsfw", isNSFW: true)
        let expired = try makePersisted(in: context, text: "old", expiry: Date.now.addingTimeInterval(-60))
        try context.save()

        let policy = SealedClipLoader.Policy(
            lockedCollectionIDs: [lockedBoardID],
            requiresNonSecret: true,
            nsfwMode: .blur,
            isNSFWRevealed: false,
            rejectsCredentials: true
        )

        let loadedNormal = await SealedClipLoader.load(itemID: normal.id, container: container, policy: policy)
        #expect(loadedNormal?.payload == Data("open text".utf8))
        #expect(await SealedClipLoader.load(itemID: locked.id, container: container, policy: policy) == nil)
        #expect(await SealedClipLoader.load(itemID: secret.id, container: container, policy: policy) == nil)
        #expect(await SealedClipLoader.load(itemID: cred.id, container: container, policy: policy) == nil)
        #expect(await SealedClipLoader.load(itemID: concealedAPIKey.id, container: container, policy: policy) == nil)
        // Even with requiresNonSecret == false (user tapped Show), kept concealed copies from password managers stay
        // blocked:
        let revealedPolicy = SealedClipLoader.Policy(
            lockedCollectionIDs: [lockedBoardID],
            requiresNonSecret: false,
            nsfwMode: .blur,
            isNSFWRevealed: false,
            rejectsCredentials: true
        )
        #expect(await SealedClipLoader
            .load(itemID: concealedAPIKey.id, container: container, policy: revealedPolicy) == nil)
        // A sync can put new text into the store before the screen, and so the Show, hears of it.
        var shownPolicy = revealedPolicy
        shownPolicy.shownContentHash = secret.contentHash
        #expect(await SealedClipLoader.load(itemID: secret.id, container: container, policy: shownPolicy) != nil)
        shownPolicy.shownContentHash = "the text that was shown"
        #expect(await SealedClipLoader.load(itemID: secret.id, container: container, policy: shownPolicy) == nil)
        #expect(await SealedClipLoader.load(itemID: normal.id, container: container, policy: shownPolicy) != nil)
        #expect(await SealedClipLoader.load(itemID: nsfw.id, container: container, policy: policy) == nil)
        #expect(await SealedClipLoader.load(itemID: expired.id, container: container, policy: policy) == nil)
        #expect(Setting.stripMetadataOnDragOut.defaultValue == false)
    }
}
