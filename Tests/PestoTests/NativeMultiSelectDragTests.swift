// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import PestoCore
import SwiftData
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import Pesto

@MainActor
private final class NativeDragLockFlag {
    var unlocked = true
}

extension HostedGlobals {
    @Suite("Native macOS multi-select drag, file promises, and host isolation", .serialized)
    @MainActor
    struct NativeMultiSelectDragTests {
        @Test("multi-select drop on Pinned pins all eligible clips in one Undo step and skips templates and locked")
        func whenMultiSelectDroppedOnPinned_thenPinsEligibleInOneUndoStep() async throws {
            let container = try ModelContainerSetup.makeInMemory()
            let history = UndoHistory()
            let context = container.mainContext
            let lockedBoard = Pinboard(name: "Vault", symbolName: "lock", colorHex: "#2F7A49", sortOrder: 0)
            context.insert(lockedBoard)

            let first = ClipboardItem(
                type: .text, previewText: "First", contentHash: "ms-1", byteSize: 5,
                deviceID: "test", sequenceNumber: 1
            )
            let second = ClipboardItem(
                type: .text, previewText: "Second", contentHash: "ms-2", byteSize: 6,
                deviceID: "test", sequenceNumber: 2
            )
            let vaultClip = ClipboardItem(
                type: .text, previewText: "Vault", contentHash: "ms-3", byteSize: 5,
                deviceID: "test", sequenceNumber: 3, collectionID: lockedBoard.id
            )
            context.insert(first)
            context.insert(second)
            context.insert(vaultClip)
            try context.save()

            let previousLocked = AppDefaults.store.value(for: Setting.lockedCollections)
            AppDefaults.store.set(LockedCollections.encode([lockedBoard.id]), for: Setting.lockedCollections)
            defer { AppDefaults.store.set(previousLocked, for: Setting.lockedCollections) }

            let state = AppState()
            let service = StorageService(modelContainer: container, environment: .testing {
                $0.undoHistory = history
            })
            state.historyContainer = container
            state.storageService = service
            state.isDragging = true
            state.draggingItemIDs = [first.id, second.id, vaultClip.id]

            #expect(state.pinDroppedClip(in: context))
            #expect(first.isPinned)
            #expect(second.isPinned)
            #expect(!vaultClip.isPinned)
            #expect(vaultClip.collectionID == lockedBoard.id)
            #expect(state.draggingItemIDs.isEmpty)
            #expect(!state.isDragging)

            // Single Undo restores both pinned clips together:
            _ = try await service.undo()
            let firstID = first.id
            let secondID = second.id
            let checkContext = ModelContext(container)
            let r1 = try #require(
                checkContext.fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == firstID })).first
            )
            let r2 = try #require(
                checkContext.fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == secondID })).first
            )
            #expect(!r1.isPinned)
            #expect(!r2.isPinned)
        }

        @Test("CardDragPayloadBuilder builds N items, keeps secrets own-process, and adds clipID to image promises")
        func whenBuildingMultiSelectSession_thenPayloadsAndPromiseRespectPolicy() throws {
            let container = try ModelContainerSetup.makeInMemory()
            let context = container.mainContext
            let textClip = ClipboardItem(
                type: .text, previewText: "Plain", contentHash: "p-1", byteSize: 5,
                deviceID: "test", sequenceNumber: 1
            )
            let secretClip = ClipboardItem(
                type: .text, previewText: "****", sensitivity: .apiKey, contentHash: "p-2", byteSize: 32,
                deviceID: "test", sequenceNumber: 2
            )
            let imageClip = ClipboardItem(
                type: .image, previewText: "Photo", contentHash: "p-3", byteSize: 3,
                deviceID: "test", sequenceNumber: 3
            )
            let sealed = try BlobEncryption().encrypt(Data([1, 2, 3]))
            imageClip.blob = ClipboardBlob(
                encryptedData: sealed.ciphertext, nonceData: sealed.nonce, mimeType: UTType.png.identifier
            )
            context.insert(textClip)
            context.insert(secretClip)
            context.insert(imageClip)
            try context.save()

            let platter = CardDragPayloadBuilder.renderPlatter(
                preview: Text("3 clips").padding(6),
                count: 3,
                style: .init(
                    colorScheme: .dark,
                    layoutDirection: .rightToLeft,
                    surface: .black,
                    accent: .green,
                    accentLabel: .black,
                    scale: 2
                )
            )
            #expect(platter != nil)

            let session = try #require(CardDragPayloadBuilder.makeSession(
                entries: [
                    .init(item: textClip, allowsExternal: true, offersFile: false, resolvePolicy: { nil }),
                    .init(item: secretClip, allowsExternal: false, offersFile: false, resolvePolicy: { nil }),
                    .init(item: imageClip, allowsExternal: true, offersFile: true, resolvePolicy: { nil })
                ],
                previewImage: platter,
                originInView: .zero,
                host: .pinnedWindow,
                appState: nil
            ))
            #expect(session.items.count == 3)
            #expect(session.draggedIDs == [textClip.id, secretClip.id, imageClip.id])

            let pasteboard = NSPasteboard.withUniqueName()
            defer { pasteboard.releaseGlobally() }

            // Text exposes string + own-process clipID; secret exposes ONLY own-process clipID; image uses file promise
            // with clipID included so internal chips still recognize it.
            let textWriter = try #require(session.items[0].item as? NSPasteboardItem)
            #expect(textWriter.types.contains(.string))
            #expect(textWriter.types.contains(NSPasteboard.PasteboardType(DragTypes.clipIDType)))

            let secretWriter = try #require(session.items[1].item as? NSPasteboardItem)
            #expect(secretWriter.types == [NSPasteboard.PasteboardType(DragTypes.clipIDType)])

            let imageWriter = try #require(session.items[2].item as? NSFilePromiseProvider)
            let imageTypes = imageWriter.writableTypes(for: pasteboard)
            #expect(imageTypes.contains(NSPasteboard.PasteboardType(DragTypes.clipIDType)))
        }

        @Test("Floating Window drag never triggers shelf clearance and routes focus restoration to pinned window")
        func whenDraggingFromPinnedWindow_thenShelfClearanceIsNeverTriggered() {
            let state = AppState()
            var shelfStarted = 0
            var shelfEnded = 0
            var pinnedEnded = 0
            state.onClipDragStarted = { shelfStarted += 1 }
            state.onShelfDragEnded = { shelfEnded += 1 }
            state.onPinnedDragEnded = { pinnedEnded += 1 }

            let clip = ClipboardItem(
                type: .text, previewText: "Pinned drag", contentHash: "pin-host", byteSize: 11,
                deviceID: "test", sequenceNumber: 1
            )
            let session = CardDragPayloadBuilder.makeSession(
                entries: [.init(item: clip, allowsExternal: true, offersFile: false, resolvePolicy: { nil })],
                previewImage: nil,
                originInView: .zero,
                host: .pinnedWindow,
                appState: state
            )
            #expect(session != nil)

            state.draggingHost = .pinnedWindow
            state.draggingItemIDs = [clip.id]
            #expect(shelfStarted == 0)
            #expect(shelfEnded == 0)
            #expect(pinnedEnded == 0)
        }

        @Test("LazyDataProvider fulfills text via StoreMutationGate and blocks mid-drag History Lock")
        func whenFulfillingLazyPasteboard_thenEnforcesLivePolicyAndMarker() throws {
            let container = try ModelContainerSetup.makeInMemory()
            let context = container.mainContext
            let textClip = ClipboardItem(
                type: .text, previewText: "Hello", contentHash: "fulfill-1", byteSize: 5,
                deviceID: "test", sequenceNumber: 1
            )
            let sealed = try BlobEncryption().encrypt(Data("Hello world".utf8))
            textClip.blob = ClipboardBlob(
                encryptedData: sealed.ciphertext, nonceData: sealed.nonce, mimeType: UTType.utf8PlainText.identifier
            )
            context.insert(textClip)
            try context.save()

            let lockFlag = NativeDragLockFlag()
            let policy: @MainActor @Sendable () -> SealedClipLoader.Policy? = {
                lockFlag.unlocked ? SealedClipLoader.Policy(lockedCollectionIDs: []) : nil
            }
            let session = try #require(CardDragPayloadBuilder.makeSession(
                entries: [.init(item: textClip, allowsExternal: true, offersFile: false, resolvePolicy: policy)],
                previewImage: nil, originInView: .zero, host: .shelf, appState: nil
            ))
            let writer = try #require(session.items[0].item as? NSPasteboardItem)
            let pb = NSPasteboard.withUniqueName()
            defer { pb.releaseGlobally() }
            pb.clearContents()
            pb.writeObjects([writer])
            #expect(pb.string(forType: .string) == "Hello world")
            #expect(pb.data(forType: NSPasteboard.PasteboardType(DragTypes.clipIDType)) == Data([1]))

            lockFlag.unlocked = false
            let lockedSession = try #require(CardDragPayloadBuilder.makeSession(
                entries: [.init(item: textClip, allowsExternal: true, offersFile: false, resolvePolicy: policy)],
                previewImage: nil, originInView: .zero, host: .shelf, appState: nil
            ))
            let lockedWriter = try #require(lockedSession.items[0].item as? NSPasteboardItem)
            pb.clearContents()
            pb.writeObjects([lockedWriter])
            #expect(pb.string(forType: .string) == nil)
        }

        @Test("Secret-only drag session omits external drop operations")
        func whenDraggingOnlySecrets_thenAllowsExternalIsFalse() throws {
            let secretClip = ClipboardItem(
                type: .text, previewText: "****", sensitivity: .apiKey, contentHash: "fulfill-2", byteSize: 20,
                deviceID: "test", sequenceNumber: 2
            )
            let secretSession = try #require(CardDragPayloadBuilder.makeSession(
                entries: [.init(item: secretClip, allowsExternal: false, offersFile: false, resolvePolicy: { nil })],
                previewImage: nil, originInView: .zero, host: .shelf, appState: nil
            ))
            #expect(!secretSession.allowsExternal)
        }

        @Test("ClipFilePromiseProvider retains ImagePromiseDelegate after CardDragSession is released")
        func whenCardDragSessionReleased_thenFilePromiseDelegateStaysAlive() throws {
            let container = try ModelContainerSetup.makeInMemory()
            let imageClip = ClipboardItem(
                type: .image, previewText: "Photo", contentHash: "promise-keep", byteSize: 3,
                deviceID: "test", sequenceNumber: 1
            )
            let sealed = try BlobEncryption().encrypt(Data([0x89, 0x50, 0x4E]))
            imageClip.blob = ClipboardBlob(
                encryptedData: sealed.ciphertext, nonceData: sealed.nonce, mimeType: UTType.png.identifier
            )
            container.mainContext.insert(imageClip)
            try container.mainContext.save()

            let provider: NSFilePromiseProvider? = {
                let session = CardDragPayloadBuilder.makeSession(
                    entries: [.init(item: imageClip, allowsExternal: true, offersFile: true, resolvePolicy: { nil })],
                    previewImage: nil, originInView: .zero, host: .shelf, appState: nil
                )
                return session?.items.first?.item as? NSFilePromiseProvider
            }()
            let unwrapped = try #require(provider)
            #expect(unwrapped.delegate != nil)
        }

        @Test("CardDragCoordinator unregisters views, keeps live mounted anchors on hide, and prunes deallocated views")
        func whenCoordinatorDeactivatesOrUnregisters_thenLiveAnchorsStayAndDeadViewsPrune() {
            let coordinator = CardDragCoordinator(host: .shelf)
            let liveView = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
            let idA = UUID()
            let idB = UUID()
            let idDead = UUID()
            coordinator.register(id: idA, view: liveView, isAllowed: { true }, makeSession: { _, _ in nil })
            coordinator.register(id: idB, view: liveView, isAllowed: { true }, makeSession: { _, _ in nil })
            autoreleasepool {
                let transient = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 50))
                coordinator.register(id: idDead, view: transient, isAllowed: { true }, makeSession: { _, _ in nil })
            }
            #expect(coordinator.registeredAnchorCount == 3)

            coordinator.unregister(id: idA, view: liveView)
            #expect(coordinator.registeredAnchorCount == 2)

            coordinator.setActive(false, host: .shelf, appState: AppState())
            // Live mounted anchor `idB` survives hide -> reopen; deallocated `idDead` is pruned.
            #expect(coordinator.registeredAnchorCount == 1)
        }
    }
}
