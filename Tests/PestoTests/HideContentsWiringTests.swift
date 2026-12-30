// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import PestoCore
import SwiftUI
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("HideContentsWiring", .serialized)
    @MainActor
    final class HideContentsWiringTests {
        @Test("toggling Hide Clip Contents clears revealed secrets generation and activates CardConcealment")
        func whenHideContentsToggled_thenRevealedSecretClearsAndCardConcealmentActivates() throws {
            let delegate = AppDelegate()
            let state = delegate.appState

            #expect(!state.isContentHiddenManually)
            #expect(!state.isContentCovered(screenSharingPrivacy: false))

            delegate.statusToggleContentHidden()

            #expect(state.isContentHiddenManually)
            let covered = state.isContentCovered(screenSharingPrivacy: false)
            #expect(covered)

            let card = ClipboardCard(
                item: ClipboardItem(
                    type: .text,
                    previewText: "••••1234",
                    sensitivity: .apiKey,
                    contentHash: UUID().uuidString,
                    byteSize: 12,
                    deviceID: "test",
                    sequenceNumber: 1
                ),
                isPrivacyBlurred: covered,
                hideSecretsGeneration: 1
            )
            #expect(card.isCoveredForPrivacy)
            #expect(card.concealment.isConcealed)
            #expect(!card.concealment.allowsDecode)
            #expect(!card.concealment.allowsHoverDetail)
            #expect(!card.concealment.allowsQuickLook)
            #expect(!card.concealment.allowsAIActions)
            #expect(!card.concealment.allowsDrag)
            #expect(!card.concealment.allowsExternalDrag)
            #expect(card.revealedSecret == nil)
            let coveredSession = CardDragPayloadBuilder.makeSession(
                entries: [.init(
                    item: card.item,
                    allowsExternal: card.concealment.allowsExternalDrag,
                    offersFile: false,
                    resolvePolicy: { nil }
                )],
                previewImage: nil,
                originInView: .zero,
                host: .shelf,
                appState: nil
            )
            let coveredWriter = try #require(coveredSession?.items.first?.item as? NSPasteboardItem)
            #expect(coveredWriter.types == [NSPasteboard.PasteboardType(DragTypes.clipIDType)])
            #expect(!coveredWriter.types.contains(.string))

            delegate.statusToggleContentHidden()
            #expect(!state.isContentHiddenManually)
        }

        @Test("Show Clip Contents also lifts a share's cover, and Hide, Shortcuts and a Focus never do")
        func whenAShareIsCovering_thenOnlyShowClipContentsLiftsIt() {
            let previousPrivacy = AppDefaults.store.value(for: Setting.screenSharingPrivacy)
            defer { AppDefaults.store.set(previousPrivacy, for: Setting.screenSharingPrivacy) }
            AppDefaults.store.set(true, for: Setting.screenSharingPrivacy)
            let delegate = AppDelegate()
            let state = delegate.appState
            var ended = 0
            state.onShareEndedByPerson = {
                ended += 1
                state.isScreenBeingShared = false
            }
            state.isScreenBeingShared = true
            #expect(delegate.isContentCoveredNow)

            state.isContentHiddenManually = true
            state.isContentHiddenManually = false
            #expect(delegate.isContentCoveredNow, "an automatic Show leaves the share covered")
            #expect(ended == 0)

            delegate.statusToggleContentHidden()
            #expect(!delegate.isContentCoveredNow)
            #expect(ended == 1)

            delegate.statusToggleContentHidden()
            #expect(state.isContentHiddenManually, "with nothing covered the same item hides")
        }

        @Test("recent searches are not offered while clip contents are covered")
        func whenCovered_thenNoRecentSearches() {
            let state = AppState()
            #expect(state.offersRecentSearches(true, history: ["salary"]))
            state.isContentHiddenManually = true
            #expect(!state.offersRecentSearches(true, history: ["salary"]))
        }

        @Test("Stack HUD hides preview when screen sharing or manual cover is active and updates live")
        func whenStackIsCovered_thenStackHUDReflectsCoverOnShowAndLive() {
            let previousPrivacy = AppDefaults.store.value(for: Setting.screenSharingPrivacy)
            defer { AppDefaults.store.set(previousPrivacy, for: Setting.screenSharingPrivacy) }

            let delegate = AppDelegate()
            let state = delegate.appState
            let stack = PasteStack(items: [
                PasteStack.Item(previewText: "secret clip", payloadKind: .text("secret clip")),
                PasteStack.Item(previewText: "second clip", payloadKind: .text("second clip"))
            ])

            AppDefaults.store.set(true, for: Setting.screenSharingPrivacy)
            state.isScreenBeingShared = true
            delegate.stackHUDController.show(
                stack: stack, pastesWithCommandV: true, isCovered: delegate.isContentCoveredNow
            )
            defer { delegate.stackHUDController.hide() }

            #expect(delegate.stackHUDController.viewModel.isCovered)

            state.isScreenBeingShared = false
            #expect(!delegate.stackHUDController.viewModel.isCovered)

            delegate.statusToggleContentHidden()
            #expect(delegate.stackHUDController.viewModel.isCovered)

            delegate.statusToggleContentHidden()
            #expect(!delegate.stackHUDController.viewModel.isCovered)

            state.isScreenBeingShared = true
            #expect(delegate.stackHUDController.viewModel.isCovered)
            AppDefaults.store.set(false, for: Setting.screenSharingPrivacy)
            delegate.applyScreenShareSetting()
            #expect(!delegate.stackHUDController.viewModel.isCovered)
        }

        @Test("Secret card drag registers in-memory text only without clip-id file promise or cleartext temp file")
        func whenDraggingSecretCard_thenNoCleartextTempFileIsRegistered() throws {
            let item = ClipboardItem(
                type: .text,
                previewText: "••••1234",
                sensitivity: .apiKey,
                contentHash: UUID().uuidString,
                byteSize: 24,
                deviceID: "test",
                sequenceNumber: 1
            )
            let sealed = try BlobEncryption().encrypt(Data("sk-test-secret-1234567890".utf8))
            item.blob = ClipboardBlob(
                encryptedData: sealed.ciphertext,
                nonceData: sealed.nonce,
                mimeType: "public.utf8-plain-text"
            )
            let card = ClipboardCard(item: item, isPrivacyBlurred: false)
            #expect(card.concealment.allowsDrag)
            #expect(!card.concealment.allowsExternalDrag)
            #expect(!ClipboardCard.offersFileRepresentation(for: item))
            let unrevealedSession = try #require(CardDragPayloadBuilder.makeSession(
                entries: [.init(
                    item: item,
                    allowsExternal: card.concealment.allowsExternalDrag,
                    offersFile: ClipboardCard.offersFileRepresentation(for: item),
                    resolvePolicy: { nil }
                )],
                previewImage: nil,
                originInView: .zero,
                host: .shelf,
                appState: nil
            ))
            #expect(!unrevealedSession.allowsExternal)
            let unrevealedWriter = try #require(unrevealedSession.items.first?.item as? NSPasteboardItem)
            #expect(unrevealedWriter.types == [NSPasteboard.PasteboardType(DragTypes.clipIDType)])

            let revealedCard = ClipboardCard(item: item, isPrivacyBlurred: false, secretRevealedFromOutside: true)
            #expect(revealedCard.concealment.allowsExternalDrag)
            let revealedSession = try #require(CardDragPayloadBuilder.makeSession(
                entries: [.init(
                    item: item,
                    allowsExternal: revealedCard.concealment.allowsExternalDrag,
                    offersFile: ClipboardCard.offersFileRepresentation(for: item),
                    resolvePolicy: { SealedClipLoader.Policy(lockedCollectionIDs: [], requiresNonSecret: false) }
                )],
                previewImage: nil,
                originInView: .zero,
                host: .shelf,
                appState: nil
            ))
            let revealedWriter = try #require(revealedSession.items.first?.item as? NSPasteboardItem)
            #expect(revealedWriter.types.contains(.string))
            #expect(!revealedWriter.types.contains(.fileURL))
        }

        @Test("Secret shown on the shelf opens Clip Details unlocked and editable, and lockHistory clears it")
        func whenSecretRevealedOnShelf_thenClipDetailsOpensEditable() throws {
            let delegate = AppDelegate()
            let state = delegate.appState
            let item = ClipboardItem(
                type: .text,
                previewText: "••••1234",
                sensitivity: .apiKey,
                contentHash: "rev-1",
                byteSize: 25,
                deviceID: "test",
                sequenceNumber: 1
            )
            let sealed = try BlobEncryption().encrypt(Data("sk-test-secret-1234567890".utf8))
            item.blob = ClipboardBlob(
                encryptedData: sealed.ciphertext,
                nonceData: sealed.nonce,
                mimeType: "public.utf8-plain-text"
            )
            state.revealedSecretIDs.insert(item.id)
            delegate.requestTextEdit(of: item, secretShown: false)
            defer { delegate.textEditController.close() }

            #expect(delegate.textEditController.model?.isEditable == true)
            #expect(delegate.textEditController.model?.draft == "sk-test-secret-1234567890")

            let previousLock = AppDefaults.store.value(for: Setting.biometricLockEnabled)
            defer { AppDefaults.store.set(previousLock, for: Setting.biometricLockEnabled) }
            AppDefaults.store.set(true, for: Setting.biometricLockEnabled)
            state.draggingItemID = item.id
            state.isDragging = true
            state.isCreatingCollection = true
            state.lockHistory()
            #expect(state.revealedSecretIDs.isEmpty)
            #expect(state.draggingItemID == nil)
            #expect(!state.isDragging)
            #expect(!state.isCreatingCollection)
        }

        @Test("Switching Clip Details from a revealed secret to another clip clears the first secret's reveal")
        func whenClipDetailsSwitchesToAnotherClip_thenFirstSecretRevealIsCleared() throws {
            let delegate = AppDelegate()
            let state = delegate.appState
            let secret = ClipboardItem(
                type: .text,
                previewText: "••••1234",
                sensitivity: .apiKey,
                contentHash: "switch-1",
                byteSize: 25,
                deviceID: "test",
                sequenceNumber: 1
            )
            let sealedSecret = try BlobEncryption().encrypt(Data("sk-test-secret-1234567890".utf8))
            secret.blob = ClipboardBlob(
                encryptedData: sealedSecret.ciphertext,
                nonceData: sealedSecret.nonce,
                mimeType: "public.utf8-plain-text"
            )
            let plain = ClipboardItem(
                type: .text,
                previewText: "ordinary note",
                contentHash: "switch-2",
                byteSize: 13,
                deviceID: "test",
                sequenceNumber: 2
            )
            let sealedPlain = try BlobEncryption().encrypt(Data("ordinary note".utf8))
            plain.blob = ClipboardBlob(
                encryptedData: sealedPlain.ciphertext,
                nonceData: sealedPlain.nonce,
                mimeType: "public.utf8-plain-text"
            )

            state.revealedSecretIDs.insert(secret.id)
            delegate.requestTextEdit(of: secret, secretShown: true)
            defer { delegate.textEditController.close() }
            #expect(state.openTextEditClipID == secret.id)

            delegate.requestTextEdit(of: plain, secretShown: false)
            #expect(state.openTextEditClipID == plain.id)
            #expect(!state.revealedSecretIDs.contains(secret.id))
        }

        @Test("Secret image drag never registers a file representation, and locked drag omits payload")
        func whenSecretImageOrLockedCardDragged_thenNoTempFileOrPayloadLeaks() throws {
            let imageItem = ClipboardItem(
                type: .image,
                previewText: "Secret photo",
                sensitivity: .apiKey,
                contentHash: UUID().uuidString,
                byteSize: 8,
                deviceID: "test",
                sequenceNumber: 1
            )
            let sealed = try BlobEncryption().encrypt(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
            imageItem.blob = ClipboardBlob(
                encryptedData: sealed.ciphertext,
                nonceData: sealed.nonce,
                mimeType: "public.png"
            )
            #expect(!ClipboardCard.offersFileRepresentation(for: imageItem))

            let lockedCard = ClipboardCard(item: imageItem, isPrivacyBlurred: false, previewsAllowed: false)
            #expect(lockedCard.isDragPreviewConcealed)
            let lockedSession = try #require(CardDragPayloadBuilder.makeSession(
                entries: [.init(item: imageItem, allowsExternal: true, offersFile: false, resolvePolicy: { nil })],
                previewImage: nil, originInView: .zero, host: .shelf, appState: nil
            ))
            let lockedWriter = try #require(lockedSession.items.first?.item as? NSPasteboardItem)
            let pb = NSPasteboard.withUniqueName()
            defer { pb.releaseGlobally() }
            pb.clearContents()
            pb.writeObjects([lockedWriter])
            #expect(pb.data(forType: .png) == nil)
            #expect(pb.data(forType: NSPasteboard.PasteboardType(DragTypes.clipIDType)) == Data([1]))
        }

        @Test("Rendering a locked ClipboardCard never decrypts or repopulates PreviewTextCache (B37)")
        func whenCardRendersWhileLocked_thenPreviewTextCacheStaysEmpty() throws {
            let item = ClipboardItem(
                type: .text,
                previewText: "",
                contentHash: UUID().uuidString,
                byteSize: 20,
                deviceID: "test",
                sequenceNumber: 1
            )
            let encryption = BlobEncryption()
            let sealed = try encryption.encrypt(
                Data("sealed locked preview".utf8),
                associatedData: BlobEncryption.associatedData(itemID: item.id, field: .preview)
            )
            item.previewCiphertext = sealed.ciphertext
            item.previewNonce = sealed.nonce
            item.previewAADBound = true
            item.previewText = ""

            let sealedMeta = try encryption.encrypt(
                JSONEncoder().encode(ItemMetadata(customTitle: "Private Title")),
                associatedData: BlobEncryption.associatedData(itemID: item.id, field: .metadata)
            )
            item.metadataCiphertext = sealedMeta.ciphertext
            item.metadataNonce = sealedMeta.nonce

            LockCachePurge.clearAll()
            defer { LockCachePurge.clearAll() }

            let lockedCard = ClipboardCard(item: item, isPrivacyBlurred: false, previewsAllowed: false)
                .environment(AppState())
                .defaultAppStorage(AppDefaults.store)
            let lockedHost = NSHostingController(rootView: lockedCard)
            _ = lockedHost.sizeThatFits(in: CGSize(width: 240, height: 220))

            #expect(PreviewTextCache.shared.isEmpty)
            #expect(PreviewTextCache.shared.text(id: item.id, nonce: sealed.nonce) { nil } == nil)
            #expect(PreviewTextCache.shared.metadata(id: item.id, nonce: sealedMeta.nonce) { nil } == nil)

            // Prove the item actually decrypts when unlocked so the assertion above is not vacuous.
            let unlockedCard = ClipboardCard(item: item, isPrivacyBlurred: false, previewsAllowed: true)
                .environment(AppState())
                .defaultAppStorage(AppDefaults.store)
            let unlockedHost = NSHostingController(rootView: unlockedCard)
            _ = unlockedHost.sizeThatFits(in: CGSize(width: 240, height: 220))

            #expect(PreviewTextCache.shared.text(id: item.id, nonce: sealed.nonce) { nil } == "sealed locked preview")
            #expect(
                PreviewTextCache.shared.metadata(id: item.id, nonce: sealedMeta.nonce) { nil }?.customTitle
                    == "Private Title"
            )
        }

        @Test("In-shelf hard-secret confirmation resolves on confirm, hide, lock, and rejects re-entrancy")
        func whenInShelfHardSecretConfirmationRuns_thenLifecycleCancelsCleanlyWithoutLeaking() async {
            let clipID = UUID()
            let state = AppState()
            state.isOverlayVisible = true

            let confirmTask = Task { await state.confirmHardSecret(clipID: clipID, surface: .shelf) }
            await Task.yield()
            #expect(state.shelfHardSecretConfirmation?.clipID == clipID)
            #expect(state.shelfHardSecretConfirmation?.surface == .shelf)
            #expect(await !state.confirmHardSecret(clipID: UUID(), surface: .shelf))
            #expect(state.shelfHardSecretConfirmation?.clipID == clipID)
            state.finishHardSecretConfirmation(confirmed: true)
            #expect(await confirmTask.value)
            #expect(state.shelfHardSecretConfirmation == nil)

            let hideTask = Task { await state.confirmHardSecret(clipID: clipID, surface: .shelf) }
            await Task.yield()
            #expect(state.shelfHardSecretConfirmation != nil)
            state.isOverlayVisible = false
            #expect(await !hideTask.value)
            #expect(state.shelfHardSecretConfirmation == nil)

            state.isPinnedWindowVisible = true
            let pinnedTask = Task { await state.confirmHardSecret(clipID: clipID, surface: .pinnedWindow) }
            await Task.yield()
            #expect(state.shelfHardSecretConfirmation?.surface == .pinnedWindow)
            state.isPinnedWindowVisible = false
            #expect(await !pinnedTask.value)
            #expect(state.shelfHardSecretConfirmation == nil)

            let previousLock = AppDefaults.store.value(for: Setting.biometricLockEnabled)
            defer { AppDefaults.store.set(previousLock, for: Setting.biometricLockEnabled) }
            AppDefaults.store.set(true, for: Setting.biometricLockEnabled)
            state.completeUnlock()
            state.isOverlayVisible = true
            let lockTask = Task { await state.confirmHardSecret(clipID: clipID, surface: .shelf) }
            await Task.yield()
            #expect(state.shelfHardSecretConfirmation != nil)
            state.lockHistory()
            #expect(await !lockTask.value)
            #expect(state.shelfHardSecretConfirmation == nil)
            // Once locked, a new confirmation request is refused immediately without suspending.
            #expect(await !state.confirmHardSecret(clipID: clipID, surface: .shelf))
        }

        @Test("While confirming, held repeat Return is ignored while fresh Return confirms and Escape cancels")
        func whenConfirming_thenRepeatReturnIsIgnoredAndFreshReturnConfirms() throws {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
                styleMask: [.titled],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            let coordinator = KeyNavCoordinator()
            coordinator.isOverlayVisible = true
            coordinator.hostWindow = window
            coordinator.isConfirming = true

            var confirmed = 0
            var cancelled = 0
            coordinator.onConfirm = { confirmed += 1 }
            coordinator.onCancelConfirmation = { cancelled += 1 }

            let repeatReturn = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: true, keyCode: 36
            ))
            let freshReturn = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: 36
            ))
            let escape = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: 53
            ))

            #expect(coordinator.handle(repeatReturn) == nil)
            #expect(confirmed == 0)

            #expect(coordinator.handle(freshReturn) == nil)
            #expect(confirmed == 1)

            #expect(coordinator.handle(escape) == nil)
            #expect(cancelled == 1)
        }
    }
}
