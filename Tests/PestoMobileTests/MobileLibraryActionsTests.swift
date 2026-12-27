// SPDX-License-Identifier: MIT
import Foundation
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import PestoCore
@testable import PestoMobile

extension MobilePasteboardGlobals {
    @Suite("Library actions go through Core's undoable paths")
    @MainActor
    struct MobileLibraryActionsTests {
        @Test("a delete offers Undo, and Undo brings the clip back")
        func whenDeleted_thenUndoRestores() async throws {
            let library = try await MobileTestLibrary()
            let item = try await library.add("delete me")
            let id = item.id

            await library.state.delete([id])
            try await library.refreshed()
            #expect(library.store.item(for: id) == nil)
            #expect(library.state.undoOffer == .deleteClips(1))

            await library.state.undo()
            try await library.refreshed()
            #expect(library.store.items.contains { $0.id == id })
            #expect(library.state.undoOffer == nil)
        }

        @Test("a file clip holds only the file's place on another device: a tap copies nothing and says so")
        func whenAFileClipIsCopied_thenNothingIsWrittenAndTheReasonIsTold() async throws {
            let library = try await MobileTestLibrary()
            let service = try #require(library.state.storageService)
            let capture = try #require(ClipCapture.fileReference(URL(fileURLWithPath: "/Users/basil/recipe.pdf")))
            try await service.ingest(capture)
            try await library.refreshed()
            let item = try #require(library.store.items.first { $0.type == .file })
            AppPasteboard.general.string = "before"

            #expect(!library.state.copy(item))
            #expect(AppPasteboard.general.string == "before")
            #expect(library.state.notice?.isProblem == true)
            #expect(library.state.notice?.text == MobileAppState.noContentNotice(for: item))
            #expect(await !library.state.copyAsync(item))
            #expect(ClipContent.of(item) == nil)
        }

        @Test("the Undo offer stays 8 seconds, and long enough in a UI-test launch for a slow simulator to reach it")
        func undoOfferDuration_isLongerOnlyInAUITestLaunch() {
            #expect(MobileAppState.undoOfferDuration(for: .normal) == .seconds(8))
            #expect(MobileAppState.undoOfferDuration(for: .hostedTests) == .seconds(8))
            #expect(MobileAppState.undoOfferDuration(for: .uiTest) == .seconds(30))
        }

        @Test("Reordering manual collection clips persists as one undoable edit")
        func whenCollectionClipsReordered_thenOrderPersistsAndUndoRestoresIt() async throws {
            let fixture = try await MobileTestLibrary()
            let board = try #require(fixture.state.addCollection(named: "Recipes", existing: []))
            let first = try await fixture.add("first recipe")
            let second = try await fixture.add("second recipe")
            fixture.state.moveToCollection(first, collectionID: board.id)
            fixture.state.moveToCollection(second, collectionID: board.id)
            let library = LibraryModel()
            library.filter.scope = .collection(board.id)

            fixture.state.reorderCollectionClip(first.id, relativeTo: second.id, side: .before, in: library)
            try await fixture.refreshed()
            func order() -> [UUID] {
                CollectionOrder.sorted(fixture.store.items).map(\.id)
            }
            #expect(order() == [first.id, second.id])
            #expect(fixture.state.undoOffer != nil)

            await fixture.state.undo()
            try await fixture.refreshed()
            #expect(order() == [second.id, first.id])
        }

        @Test("A reorder ignores filtered scopes and clips moved out before dropping")
        func whenCollectionScopeOrMembershipChanges_thenDropCannotReorder() async throws {
            let fixture = try await MobileTestLibrary()
            let board = try #require(fixture.state.addCollection(named: "Recipes", existing: []))
            let first = try await fixture.add("first recipe")
            let second = try await fixture.add("second recipe")
            fixture.state.moveToCollection(first, collectionID: board.id)
            fixture.state.moveToCollection(second, collectionID: board.id)
            let library = LibraryModel()
            let undoCount = fixture.state.undoHistory?.recordedCount
            for scope in [LibraryScope.all, .pinned, .collection(UUID())] {
                library.filter.scope = scope
                fixture.state.reorderCollectionClip(first.id, relativeTo: second.id, side: .before, in: library)
            }
            library.filter.scope = .collection(board.id)
            library.query = "first"
            fixture.state.reorderCollectionClip(first.id, relativeTo: second.id, side: .before, in: library)
            #expect(fixture.state.undoHistory?.recordedCount == undoCount)

            library.query = ""
            fixture.state.moveToCollection(second, collectionID: nil)
            fixture.state.reorderCollectionClip(first.id, relativeTo: second.id, side: .before, in: library)
            #expect(first.collectionOrder == nil)
            #expect(second.collectionOrder == nil)
        }

        @Test("An explicit note in All keeps its own clip when a collection contains the same words")
        func whenCreatingAnUnfiledNote_thenAnIdenticalFiledClipStaysPut() async throws {
            let fixture = try await MobileTestLibrary()
            let board = try #require(fixture.state.addCollection(named: "Trip", existing: []))
            let existing = try await fixture.add("the same words")
            fixture.state.moveToCollection(existing, collectionID: board.id)

            let note = ClipCapture.text("the same words")?.with(captureMethod: .note)
            #expect(await fixture.state.add(note, keepsSameText: true))
            try await fixture.refreshed()
            #expect(fixture.store.items.count == 2)
            #expect(fixture.store.item(for: existing.id)?.collectionID == board.id)
            #expect(fixture.store.items.contains { $0.id != existing.id && $0.collectionID == nil })
        }

        @Test("a picture added from iOS is judged after it is saved, and then its row is no longer covered")
        func whenAPictureIsAdded_thenItIsUncoveredOnceJudged() async throws {
            let library = try await MobileTestLibrary()
            let size = CGSize(width: 40, height: 30)
            let png = UIGraphicsImageRenderer(size: size).pngData { context in
                UIColor.systemTeal.setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }

            #expect(await library.state.add(ClipCapture.picture(png, typeIdentifier: UTType.png.identifier)))
            let item = try await library.settle()

            #expect(item.type == .image)
            #expect(!item.analysisPending)
            #expect(!library.state.secretReveal.concealment(for: item, nsfwMode: .blur).isConcealed)
        }

        @Test("a copy too large for one clip is refused, and the refusal is shown")
        func whenTooLarge_thenTheRefusalIsShown() async throws {
            let library = try await MobileTestLibrary()
            let huge = String(repeating: "a", count: ClipSizePolicy.maxTextBytes + 1)

            let added = await library.state.add(ClipCapture.text(huge))

            #expect(!added)
            #expect(library.state.notice?.isProblem == true)
            #expect(library.state.notice?.text.isEmpty == false)
        }

        @Test("Clear History keeps pinned clips and empties Undo")
        func whenCleared_thenPinnedStayAndUndoIsEmpty() async throws {
            let library = try await MobileTestLibrary()
            let pinned = try await library.add("keep me")
            let pinnedID = pinned.id
            await library.state.togglePin(pinnedID)
            let loose = try await library.add("lose me")
            await library.state.delete([loose.id])
            _ = try await library.add("lose me too")
            #expect(library.state.undoHistory?.undoLabel != nil)

            await library.state.clearHistory()
            try await library.refreshed()

            #expect(library.store.items.map(\.id) == [pinnedID])
            #expect(library.state.undoHistory?.undoLabel == nil)
            #expect(library.state.undoOffer == nil)
        }

        @Test("Copy writes the clip and moves it to the front of the history")
        func whenCopied_thenItIsInFront() async throws {
            let library = try await MobileTestLibrary()
            let first = try await library.add("first clip")
            _ = try await library.add("second clip")
            #expect(library.store.items.first?.id != first.id)

            #expect(library.state.copy(first))
            try await library.refreshed()

            #expect(library.store.items.first?.id == first.id)
            #expect(AppPasteboard.general.string == "first clip")
            #expect(library.state.notice?.isProblem == false)
        }

        @Test("an edit of the title, note and tags is saved, sealed and undoable")
        func whenDetailsAreEdited_thenTheEditIsUndoable() async throws {
            let library = try await MobileTestLibrary()
            let item = try await library.add("an untitled clip")
            var edited = ClipDetailsDraft(title: " Trip ", note: "", tags: [])
            edited.tags = "travel, #Travel, , work"
            let context = try #require(item.modelContext)

            library.state.clipEditor(context: context).edit(item) { clip in
                clip.customTitle = edited.cleanTitle
                clip.userNote = edited.cleanNote
                clip.tags = edited.cleanTags
            }

            #expect(item.customTitle == "Trip")
            #expect(item.userNote == nil)
            #expect(item.tags == ["travel", "work"])
            #expect(item.legacyCustomTitle == nil)
            #expect(library.state.undoHistory?.undoLabel != nil)
        }

        @Test("a collection is renamed to a unique name and deleted with an Undo offer")
        func whenACollectionIsRenamedAndDeleted_thenBothGoThroughUndo() async throws {
            let library = try await MobileTestLibrary()
            let trip = try #require(library.state.addCollection(named: "Trip", existing: []))
            let work = try #require(library.state.addCollection(named: "Work", existing: [trip]))

            library.state.renameCollection(work, to: " Trip ", existing: [trip, work])
            #expect(work.name != "Trip")
            #expect(work.name.hasPrefix("Trip"))
            #expect(library.state.undoHistory?.undoLabel == .editCollection(work.name))

            await library.state.deleteCollection(trip.id)
            #expect(library.state.undoOffer == .deleteCollection("Trip"))
        }

        @Test("a pin saved by the storage actor reaches the clip the grid draws, and changes the card's revision")
        func whenPinnedByTheActor_thenTheGridsClipSaysSo() async throws {
            let library = try await MobileTestLibrary()
            let item = try await library.add("pin me")
            let before = ClipCard.Revision(item)

            await library.state.togglePin(item.id)
            try await library.refreshed()

            let drawn = try #require(library.store.item(for: item.id))
            #expect(drawn.isPinned)
            #expect(ClipCard.Revision(drawn) != before)
        }

        @Test("dropping a clip onto the Pinned chip pins it with Undo and rejects locked-collection clips")
        func whenClipIsDroppedOnPinned_thenItIsPinned() async throws {
            let library = try await MobileTestLibrary()
            let item = try await library.add("pin by drop")
            #expect(!item.isPinned)

            await library.state.pinDraggedClip(item.id)
            try await library.refreshed()
            #expect(try #require(library.store.item(for: item.id)).isPinned)
            #expect(library.state.undoHistory?.undoLabel != nil)

            await library.state.pinDraggedClip(item.id)
            try await library.refreshed()
            #expect(try #require(library.store.item(for: item.id)).isPinned)

            let lockedBoard = try #require(library.state.addCollection(named: "Vault", existing: []))
            let lockedItem = try await library.add("vault secret")
            library.state.moveToCollection(lockedItem, collectionID: lockedBoard.id)
            try await AppDefaults.withIsolatedStore {
                AppDefaults.store.set(lockedBoard.id.uuidString, for: Setting.lockedCollections)
                await library.state.pinDraggedClip(lockedItem.id)
                try await library.refreshed()
                let reloaded = try #require(library.store.item(for: lockedItem.id))
                #expect(!reloaded.isPinned)
            }
        }

        @Test("reordering a collection chip by drop fetches fresh collections and updates sortOrder with Undo")
        func whenCollectionChipIsReorderedByDrop_thenSortOrderUpdates() async throws {
            let library = try await MobileTestLibrary()
            let first = try #require(library.state.addCollection(named: "First", existing: []))
            let second = try #require(library.state.addCollection(named: "Second", existing: [first]))
            let third = try #require(library.state.addCollection(named: "Third", existing: [first, second]))

            library.state.reorderCollection(third.id, relativeTo: first.id, side: .before)
            let ordered = [first, second, third]
                .sorted { $0.sortOrder < $1.sortOrder }
                .map(\.id)
            #expect(ordered == [third.id, first.id, second.id])
            #expect(library.state.undoHistory?.undoLabel != nil)
        }

        @Test("copyAsync, copy, finishCopy, and copyJoined refuse locked history and closed locked collections")
        func whenLockedOrInClosedLockedCollection_thenCopyIsRefused() async throws {
            let lock = MobileHistoryLock(
                authenticator: StubUserAuthenticator(available: true, grants: true),
                grace: AuthenticationGrace(),
                isEnabled: { true }
            )
            let fixture = try await MobileTestLibrary(lock: lock)
            _ = await fixture.state.unlockHistory()
            let plain = try await fixture.add("plain clip")
            let vault = try #require(fixture.state.addCollection(named: "Vault", existing: []))
            let vaultClip = try await fixture.add("vault clip")
            fixture.state.moveToCollection(vaultClip, collectionID: vault.id)

            try await AppDefaults.withIsolatedStore {
                AppDefaults.store.set(vault.id.uuidString, for: Setting.lockedCollections)
                AppPasteboard.general.string = "untouched"

                #expect(await !fixture.state.copyAsync(vaultClip))
                #expect(!fixture.state.copy(vaultClip))
                #expect(!fixture.state.finishCopy(vaultClip, content: .text("vault clip")))
                #expect(!fixture.state.copyJoined([plain, vaultClip]))
                #expect(AppPasteboard.general.string == "untouched")

                _ = await fixture.state.secretReveal.openCollection(vault.id, reason: "Open vault")
                #expect(await fixture.state.copyAsync(vaultClip))
                #expect(AppPasteboard.general.string == "vault clip")

                AppPasteboard.general.string = "before-lock"
                fixture.state.lockHistory()
                #expect(await !fixture.state.copyAsync(plain))
                #expect(!fixture.state.copy(plain))
                #expect(!fixture.state.finishCopy(plain, content: .text("plain clip")))
                #expect(!fixture.state.copyJoined([plain, vaultClip]))
                #expect(AppPasteboard.general.string == "before-lock")
            }
        }

        @Test("pending sensitivity analysis and secrets mark clipboard writes as protected without revealing")
        func whenClipIsSecretOrPending_thenClipboardWriteIsProtectedAndHidden() async throws {
            let fixture = try await MobileTestLibrary()
            let plain = try await fixture.add("regular note")
            #expect(!MobileAppState.isProtectedClipboardWrite(for: plain))

            plain.analysisPending = true
            #expect(MobileAppState.isProtectedClipboardWrite(for: plain))

            plain.analysisPending = false
            plain.sensitivityRaw = SensitivityCategory.apiKey.rawValue
            #expect(MobileAppState.isProtectedClipboardWrite(for: plain))

            #expect(await fixture.state.copyAsync(plain))
            #expect(!fixture.state.secretReveal.isShown(plain.id))
        }

        @Test("quick-copy slots map 1...9 cleanly and block on lock, privacy cover, locked scope, search, and modals")
        func whenQuickCopyEvaluated_thenSlotsAndBlockingGatesHold() async throws {
            let ids = (0..<3).map { _ in UUID() }
            #expect(LibraryQuickCopy.clipID(forSlot: 1, in: ids) == ids[0])
            #expect(LibraryQuickCopy.clipID(forSlot: 3, in: ids) == ids[2])
            #expect(LibraryQuickCopy.clipID(forSlot: 4, in: ids) == nil)
            #expect(LibraryQuickCopy.clipID(forSlot: 0, in: ids) == nil)
            #expect(LibraryQuickCopy.clipID(forSlot: 10, in: ids) == nil)

            let lock = MobileHistoryLock(
                authenticator: StubUserAuthenticator(available: true, grants: true),
                grace: AuthenticationGrace(),
                isEnabled: { true }
            )
            let fixture = try await MobileTestLibrary(lock: lock)
            _ = await fixture.state.unlockHistory()
            let library = LibraryModel()
            #expect(!LibraryQuickCopy.isBlocked(library: library, appState: fixture.state, lockedScope: nil))

            #expect(LibraryQuickCopy.isBlocked(library: library, appState: fixture.state, lockedScope: UUID()))

            library.isSearching = true
            #expect(LibraryQuickCopy.isBlocked(library: library, appState: fixture.state, lockedScope: nil))
            #expect(!LibraryQuickCopy.hasModalPresentation(library: library, appState: fixture.state))
            library.isSearching = false

            library.isSelecting = true
            #expect(LibraryQuickCopy.isBlocked(library: library, appState: fixture.state, lockedScope: nil))
            library.isSelecting = false

            library.openClipID = UUID()
            #expect(LibraryQuickCopy.isBlocked(library: library, appState: fixture.state, lockedScope: nil))
            #expect(!LibraryQuickCopy.hasModalPresentation(library: library, appState: fixture.state))
            library.openClipID = nil

            library.isComposing = true
            #expect(LibraryQuickCopy.hasModalPresentation(library: library, appState: fixture.state))
            library.isComposing = false

            library.showsSettings = true
            #expect(LibraryQuickCopy.isBlocked(library: library, appState: fixture.state, lockedScope: nil))
            #expect(LibraryQuickCopy.hasModalPresentation(library: library, appState: fixture.state))
            library.showsSettings = false

            library.pendingDelete = UUID()
            #expect(LibraryQuickCopy.isBlocked(library: library, appState: fixture.state, lockedScope: nil))
            #expect(LibraryQuickCopy.hasModalPresentation(library: library, appState: fixture.state))
            library.pendingDelete = nil

            fixture.state.secretReveal.isHiddenByHand = true
            #expect(LibraryQuickCopy.isBlocked(library: library, appState: fixture.state, lockedScope: nil))
            fixture.state.secretReveal.isHiddenByHand = false

            fixture.state.secretReveal.coversWhileCaptured = true
            fixture.state.secretReveal.isScreenCaptured = true
            #expect(LibraryQuickCopy.isBlocked(library: library, appState: fixture.state, lockedScope: nil))
            fixture.state.secretReveal.isScreenCaptured = false

            fixture.state.showsWelcome = true
            #expect(LibraryQuickCopy.isBlocked(library: library, appState: fixture.state, lockedScope: nil))
            fixture.state.showsWelcome = false

            fixture.state.lockHistory()
            #expect(LibraryQuickCopy.isBlocked(library: library, appState: fixture.state, lockedScope: nil))
        }
    }
}
