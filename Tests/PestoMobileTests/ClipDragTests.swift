// SPDX-License-Identifier: MIT
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import PestoCore
@testable import PestoMobile

@Suite("A card dragged out of the grid")
@MainActor
struct ClipDragTests {
    private func internalProvider(for item: ClipboardItem) -> NSItemProvider {
        ClipDrag.lazyProvider(for: item, container: nil, allowsExternal: false, resolvePolicy: { nil })
    }

    @Test("text goes out as text, links as URLs, and pictures as image representations, each with the clip's id")
    func whenDragged_thenOtherAppsGetTheContent() async throws {
        let library = try await MobileTestLibrary()
        let openPolicy: @MainActor @Sendable () -> SealedClipLoader.Policy? = {
            SealedClipLoader.Policy(lockedCollectionIDs: [])
        }
        let textItem = try await library.add("basil")
        let text = ClipDrag.lazyProvider(
            for: textItem, container: library.state.historyContainer, allowsExternal: true, resolvePolicy: openPolicy
        )
        #expect(text.hasItemConformingToTypeIdentifier(UTType.utf8PlainText.identifier))
        #expect(text.registeredTypeIdentifiers.contains(ClipDrag.clipIDType.identifier))

        let linkItem = try await library.add("https://copypesto.net/")
        let link = ClipDrag.lazyProvider(
            for: linkItem, container: library.state.historyContainer, allowsExternal: true, resolvePolicy: openPolicy
        )
        #expect(link.hasItemConformingToTypeIdentifier(UTType.url.identifier))

        let pictureItem = ClipboardItem(
            type: .image, previewText: "Photo", contentHash: "drag-png", byteSize: 3,
            deviceID: "test", sequenceNumber: 99
        )
        let sealed = try BlobEncryption().encrypt(Data([1, 2, 3]))
        pictureItem.blob = ClipboardBlob(
            encryptedData: sealed.ciphertext, nonceData: sealed.nonce, mimeType: UTType.png.identifier
        )
        let picture = ClipDrag.lazyProvider(
            for: pictureItem, container: library.state.historyContainer, allowsExternal: true, resolvePolicy: openPolicy
        )
        #expect(picture.hasItemConformingToTypeIdentifier(UTType.png.identifier))
    }

    @Test("A locked collection drag carries an internal ID without public content")
    func whenDragStaysInPesto_thenOnlyTheInternalIDIsRegistered() async throws {
        let library = try await MobileTestLibrary()
        let item = try await library.add("Locked clip")
        let provider = internalProvider(for: item)
        #expect(provider.registeredTypeIdentifiers == [ClipDrag.clipIDType.identifier])
        #expect(await ClipDrag.clipIDs(in: [provider]) == [item.id])
    }

    @Test("a drop reads the clip's id back, and a drop from elsewhere has none")
    func whenDropped_thenTheIdComesBack() async throws {
        let library = try await MobileTestLibrary()
        let item = try await library.add("basil")
        let own = internalProvider(for: item)
        #expect(await ClipDrag.clipIDs(in: [own]) == [item.id])

        let foreign = NSItemProvider(object: "from another app" as NSString)
        #expect(await ClipDrag.clipIDs(in: [foreign]).isEmpty)
        #expect(!ClipDrag.isOwnDrag([foreign]))
        #expect(ClipDrag.isOwnDrag([own]))
        #expect(ClipDrag.isOwnDrag([ClipDrag.collectionProvider(for: UUID())]))
    }

    @Test("lazyProvider blocks external content for unrevealed secrets and locked collections")
    func whenProtectedClipUsesLazyProvider_thenOnlyInternalClipIDIsRegistered() async throws {
        let library = try await MobileTestLibrary()
        let item = try await library.add("open text")
        try await library.service.ingest(#require(ClipCapture.text("ghp_8fK2mQ9xLr4TzW7nB1vC6yH3sJ5dE0aGpU2i")))
        let secret = try await library.settle()

        let protected = ClipDrag.lazyProvider(
            for: secret, container: library.state.historyContainer, allowsExternal: false,
            resolvePolicy: { SealedClipLoader.Policy(lockedCollectionIDs: []) }
        )
        #expect(protected.registeredTypeIdentifiers == [ClipDrag.clipIDType.identifier])
        #expect(await ClipDrag.clipIDs(in: [protected]) == [secret.id])

        @MainActor
        final class LockBox {
            var unlocked = true
        }
        let lock = LockBox()
        let normal = ClipDrag.lazyProvider(
            for: item, container: library.state.historyContainer, allowsExternal: true,
            resolvePolicy: {
                guard lock.unlocked else { return nil }
                return SealedClipLoader.Policy(lockedCollectionIDs: [], requiresNonSecret: true, nsfwMode: .blur)
            }
        )
        #expect(normal.hasItemConformingToTypeIdentifier(UTType.utf8PlainText.identifier))

        // Mid-drag History Lock refuses fulfillment cleanly:
        lock.unlocked = false
        let refused: Bool = await withCheckedContinuation { continuation in
            normal.loadDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier) { data, error in
                continuation.resume(returning: data == nil || error != nil)
            }
        }
        #expect(refused)
    }

    @Test("masked secrets and NSFW cards allow drag on iOS while screen-share cover still blocks it")
    func whenSecretOrNSFWCardOnIOS_thenAllowsDragForFilingAndInMemoryTransfer() async throws {
        let library = try await MobileTestLibrary()
        let secretValue = "ghp_8fK2mQ9xLr4TzW7nB1vC6yH3sJ5dE0aGpU2i"
        try await library.service.ingest(#require(ClipCapture.text(secretValue)))
        let secret = try await library.settle()
        #expect(secret.sensitivityRaw != nil)

        let nsfw = try await library.add("sensitive photo")
        nsfw.isNSFW = true

        let secretConcealment = library.state.secretReveal.concealment(for: secret, nsfwMode: .blur)
        #expect(secretConcealment.isConcealed)
        #expect(secretConcealment.allowsDrag)

        let nsfwConcealment = library.state.secretReveal.concealment(for: nsfw, nsfwMode: .blur)
        #expect(nsfwConcealment.isNSFWBlurred)
        #expect(nsfwConcealment.allowsDrag)

        // Pinning a dragged masked secret succeeds on iOS.
        await library.state.pinDraggedClip(secret.id)
        #expect(secret.isPinned)

        // Screen-share / Hide Clip Contents cover still blocks drag.
        library.state.secretReveal.isHiddenByHand = true
        #expect(!library.state.secretReveal.concealment(for: secret, nsfwMode: .blur).allowsDrag)
        #expect(!library.state.secretReveal.concealment(for: nsfw, nsfwMode: .blur).allowsDrag)
    }

    @Test("iOS DragVisualTokens expose touch-density grammar and LibraryModel clears draggingClipID")
    func whenIOSTokensAndDragStateChecked_thenMatchExpectations() {
        #expect(DragVisualTokens.sourceDimmedOpacity == 0.35)
        #expect(DragVisualTokens.targetScale == 1.04)
        #expect(DragVisualTokens.targetFillOpacity == 0.28)
        #expect(DragVisualTokens.targetBorderWidth == 2)
        #expect(DragVisualTokens.insertionBarWidth == 3)
        #expect(DragVisualTokens.chipInsertionHeight == 24)
        #expect(DragVisualTokens.insertionGlowRadius == 2)

        let model = LibraryModel()
        let id = UUID()
        model.draggingClipID = id
        model.open(id)
        #expect(model.draggingClipID == nil)

        model.draggingClipID = id
        model.didCopy(id)
        #expect(model.draggingClipID == nil)

        model.draggingClipID = id
        model.closeEverything()
        #expect(model.draggingClipID == nil)
    }

    @Test("dropping a clip on All unfiles it, and refuses extracting from a locked collection")
    func whenClipDroppedOnAll_thenUnfilesUnlockedAndBlocksLocked() async throws {
        let library = try await MobileTestLibrary()
        let openBoard = try #require(library.state.addCollection(named: "Work", existing: []))
        let lockedBoard = try #require(library.state.addCollection(named: "Vault", existing: [openBoard]))
        let item = try await library.add("Move me back to All")
        library.state.moveToCollection(item, collectionID: openBoard.id)
        #expect(item.collectionID == openBoard.id)

        let provider = internalProvider(for: item)
        #expect(library.state.unfileDraggedClip(from: [provider]))
        for _ in 0..<40 where item.collectionID != nil {
            try? await Task.sleep(for: .milliseconds(25))
        }
        #expect(item.collectionID == nil)

        // Now move into a locked collection and verify dropping on All refuses extraction:
        library.state.moveToCollection(item, collectionID: lockedBoard.id)
        let previousLocked = AppDefaults.store.value(for: Setting.lockedCollections)
        AppDefaults.store.set(LockedCollections.encode([lockedBoard.id]), for: Setting.lockedCollections)
        defer { AppDefaults.store.set(previousLocked, for: Setting.lockedCollections) }

        let lockedProvider = internalProvider(for: item)
        #expect(library.state.unfileDraggedClip(from: [lockedProvider]))
        try? await Task.sleep(for: .milliseconds(150))
        #expect(item.collectionID == lockedBoard.id)
    }

    @Test("reorderCollections updates sortOrder cleanly across displayed and hidden collections")
    func whenCollectionsReorderedFromSidebar_thenOrderPersists() async throws {
        let library = try await MobileTestLibrary()
        let alpha = try #require(library.state.addCollection(named: "Alpha", existing: []))
        let beta = try #require(library.state.addCollection(named: "Beta", existing: [alpha]))
        let gamma = try #require(library.state.addCollection(named: "Gamma", existing: [alpha, beta]))

        library.state.reorderCollections(fromOffsets: IndexSet(integer: 2), toOffset: 0, among: [alpha, beta, gamma])
        #expect(gamma.sortOrder < alpha.sortOrder)
        #expect(alpha.sortOrder < beta.sortOrder)
    }

    @Test("multi-select drop reads all clip IDs and files/pins them in one step while respecting locked collections")
    func whenMultipleClipsDroppedOnChip_thenAllEligibleMoveTogether() async throws {
        let library = try await MobileTestLibrary()
        let work = try #require(library.state.addCollection(named: "Work", existing: []))
        let vault = try #require(library.state.addCollection(named: "Vault", existing: [work]))
        let first = try await library.add("First clip")
        let second = try await library.add("Second clip")
        let lockedClip = try await library.add("Vault clip")
        library.state.moveToCollection(lockedClip, collectionID: vault.id)

        let previousLocked = AppDefaults.store.value(for: Setting.lockedCollections)
        AppDefaults.store.set(LockedCollections.encode([vault.id]), for: Setting.lockedCollections)
        defer { AppDefaults.store.set(previousLocked, for: Setting.lockedCollections) }

        let providers = [
            internalProvider(for: first),
            internalProvider(for: second),
            internalProvider(for: lockedClip)
        ]
        #expect(await ClipDrag.clipIDs(in: providers) == [first.id, second.id, lockedClip.id])

        #expect(library.state.fileDraggedClip(from: providers, into: work.id))
        for _ in 0..<40 where first.collectionID != work.id || second.collectionID != work.id {
            try? await Task.sleep(for: .milliseconds(25))
        }
        #expect(first.collectionID == work.id)
        #expect(second.collectionID == work.id)
        #expect(lockedClip.collectionID == vault.id)

        // Ordering puts the lead clip first while preserving visible grid order for the rest.
        let ordered = MultiSelectDragOverlay.Coordinator.orderedDragIDs(
            lead: second.id,
            selected: [first.id, second.id, lockedClip.id],
            visibleOrder: [lockedClip.id, first.id, second.id]
        )
        #expect(ordered == [second.id, lockedClip.id, first.id])
    }
}
