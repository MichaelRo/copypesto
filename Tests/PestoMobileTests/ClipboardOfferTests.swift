// SPDX-License-Identifier: MIT
import Foundation
import Testing
import UIKit
@testable import PestoCore
@testable import PestoMobile

extension MobilePasteboardGlobals {
    @Suite("What was copied elsewhere is offered once, and read only when the person asked for it", .serialized)
    @MainActor
    struct ClipboardOfferTests {
        @Test("a new change with something in it is offered, or added when adding is on; anything else is nothing")
        func whenDeciding_thenOnlyANewChangeCounts() {
            #expect(ClipboardOffer
                .decide(changeCount: 5, lastSeen: 4, hasContent: true, addsAutomatically: false) == .offer)
            #expect(ClipboardOffer
                .decide(changeCount: 5, lastSeen: 4, hasContent: true, addsAutomatically: true) == .addNow)
            #expect(ClipboardOffer
                .decide(changeCount: 5, lastSeen: 5, hasContent: true, addsAutomatically: true) == .nothing)
            #expect(ClipboardOffer.decide(changeCount: 6, lastSeen: 5, hasContent: false, addsAutomatically: false)
                == .nothing)
        }

        private func pasteboard() -> UIPasteboard {
            UIPasteboard.withUniqueName()
        }

        @Test("with adding off the change is offered once, and Pesto's own copy is never offered")
        func whenAddingIsOff_thenOfferedOnceAndNeverPestosOwn() async throws {
            let library = try await MobileTestLibrary()
            let board = pasteboard()
            // A throwaway store: the last-seen change count is one process-wide setting that every other suite's
            // activation writes, so on a busy runner it changed under this test.
            let defaults = ThrowawayDefaults.make()
            defaults.set(false, for: Setting.addsCopiesOnOpen)
            board.string = "copied in Safari"

            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.clipboardOfferCount == board.changeCount)
            try await library.refreshed()
            #expect(!library.store.items.contains { $0.displayPreviewText == "copied in Safari" }, "nothing was read")

            library.state.dismissClipboardOffer()
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.clipboardOfferCount == nil, "the same change is not offered twice")

            MobileClipboard.write(.text("copied from Pesto"), protected: false, to: board, defaults: defaults)
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.clipboardOfferCount == nil, "Pesto's own copy is not offered")
        }

        @Test("a deferred change count never turns Pesto's write into an offer or hides the next copy")
        func whenTheOwnWriteCountArrivesLate_thenOnlyTheNextExternalCopyIsOffered() async throws {
            let library = try await MobileTestLibrary()
            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()
            defaults.set(false, for: Setting.addsCopiesOnOpen)
            MobileClipboard.write(.text("copied from Pesto"), protected: false, to: board, defaults: defaults)
            defaults.set(board.changeCount - 1, for: Setting.lastSeenPasteboardChange)

            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.clipboardOfferCount == nil)
            #expect(!library.state.hasSupportedPasteboardContent)

            board.string = "next external copy"
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.clipboardOfferCount == board.changeCount)
            #expect(library.state.hasSupportedPasteboardContent)
        }

        @Test("an empty or unsupported clipboard removes the offer and hides the toolbar paste action")
        func whenClipboardNoLongerHasSupportedContent_thenPasteIsHidden() async throws {
            let library = try await MobileTestLibrary()
            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()
            board.string = "a supported clipboard item"
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.hasSupportedPasteboardContent)
            #expect(library.state.clipboardOfferCount != nil)

            board.items = [["com.copypesto.unsupported": Data([0x01])]]
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(!library.state.hasSupportedPasteboardContent)
            #expect(library.state.clipboardOfferCount == nil)
        }

        @Test("the library ignores a picture copied by the keyboard and saves an external copy normally")
        func whenTheKeyboardWritesAPicture_thenOnlyTheExternalCopyIsAccepted() async throws {
            let library = try await MobileTestLibrary()
            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()
            let png = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).pngData { _ in }
            board.items = [KeyboardPicturePaste.item(for: png)]
            #expect(board.hasImages)

            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(!library.state.hasSupportedPasteboardContent)
            #expect(library.state.clipboardOfferCount == nil)

            board.items = [["public.png": png]]
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.hasSupportedPasteboardContent)
            #expect(library.state.clipboardOfferCount == board.changeCount)
        }

        @Test("a Files-only clipboard URL is supported and offered as a file clip")
        func whenOnlyAFileURLIsOnTheClipboard_thenPasteIsOffered() async throws {
            let library = try await MobileTestLibrary()
            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()
            let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("paste-fixture.pdf")
            board.items = [["public.file-url": scratch.absoluteString]]
            #expect(board.hasURLs)

            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)

            #expect(library.state.hasSupportedPasteboardContent)
            #expect(library.state.clipboardOfferCount == board.changeCount)
        }

        @Test("a foreground change is offered even with automatic capture on open enabled")
        func whenTheClipboardChangesWhileActive_thenAutomaticCaptureDoesNotReadIt() async throws {
            let library = try await MobileTestLibrary()
            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()
            defaults.set(true, for: Setting.addsCopiesOnOpen)
            board.string = "copied while open"

            await library.state.clipboardDidBecomeActive(
                pasteboard: board, defaults: defaults, permitsAutomaticCapture: false
            )
            try await library.refreshed()

            #expect(library.state.clipboardOfferCount == board.changeCount)
            #expect(!library.store.items.contains { $0.displayPreviewText == "copied while open" })
        }

        @Test("returning from an inactive scene with addsCopiesOnOpen enabled captures automatically")
        func whenTheSceneReturnsWithoutBackgrounding_thenPasteAvailabilityIsRefreshed() async throws {
            let library = try await MobileTestLibrary()
            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()
            board.string = "before the interruption"
            await library.state.activate(pasteboard: board, defaults: defaults)
            #expect(library.state.clipboardOfferCount == board.changeCount)

            defaults.set(true, for: Setting.addsCopiesOnOpen)
            board.items = []
            await library.state.activate(pasteboard: board, defaults: defaults)
            #expect(!library.state.hasSupportedPasteboardContent)
            #expect(library.state.clipboardOfferCount == nil)

            board.string = "during another interruption"
            await library.state.activate(pasteboard: board, defaults: defaults)
            #expect(!library.state.hasSupportedPasteboardContent)
            #expect(library.state.clipboardOfferCount == nil)
            #expect(library.state.activationCount == 1)
            try await library.refreshed()
            #expect(library.store.items.contains { $0.displayPreviewText == "during another interruption" })
        }

        @Test("with adding on, the change is read and added through the capture path, marked as pasted")
        func whenAddingIsOn_thenItIsAdded() async throws {
            let library = try await MobileTestLibrary()
            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()
            defaults.set(true, for: Setting.addsCopiesOnOpen)
            board.string = "added on open"

            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            try await library.refreshed()

            #expect(library.state.clipboardOfferCount == nil)
            #expect(library.store.items
                .contains { $0.displayPreviewText == "added on open" && $0.captureMethod == .paste })
        }

        @Test(
            "a copy an app marks private (a password manager's), on any of its items, is never offered, and Paste hides"
        )
        func whenTheCopyIsConcealed_thenNothingIsOffered() async throws {
            for adds in [false, true] {
                #expect(ClipboardOffer.decide(
                    changeCount: 5, lastSeen: 4, hasContent: true, addsAutomatically: adds, isConcealed: true
                ) == .nothing)
            }

            let library = try await MobileTestLibrary()
            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()
            board.setItems([[
                "public.utf8-plain-text": "hunter2", "org.nspasteboard.ConcealedType": Data()
            ]])

            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)

            #expect(library.state.clipboardOfferCount == nil)
            #expect(!library.state.hasSupportedPasteboardContent)

            board.setItems([
                ["public.utf8-plain-text": "a note"],
                ["public.utf8-plain-text": "hunter2", "org.nspasteboard.ConcealedType": Data()]
            ])
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)

            #expect(library.state.clipboardOfferCount == nil)
            #expect(!library.state.hasSupportedPasteboardContent)
        }

        @Test("a copy from another device is offered or added only when the person keeps those, and is marked remote")
        func whenTheCopyCameFromAnotherDevice_thenTheSettingDecides() async throws {
            #expect(ClipboardOffer.decide(
                changeCount: 5, lastSeen: 4, hasContent: true, addsAutomatically: false,
                isFromAnotherDevice: true, keepsRemoteCopies: false
            ) == .nothing)
            #expect(ClipboardOffer.decide(
                changeCount: 5, lastSeen: 4, hasContent: true, addsAutomatically: true,
                isFromAnotherDevice: true, keepsRemoteCopies: true
            ) == .addNow)

            let library = try await MobileTestLibrary()
            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()
            defaults.set(true, for: Setting.addsCopiesOnOpen)
            board.setItems([[
                "public.utf8-plain-text": "copied on the Mac", "com.apple.is-remote-clipboard": Data()
            ]])

            // Kept unless the person turns it off: the iPhone offered a Mac's copy before the setting reached it.
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            try await library.refreshed()
            #expect(library.store.items.contains { $0.displayPreviewText == "copied on the Mac" && $0.isRemote })

            defaults.set(false, for: Setting.keepsRemoteCopies)
            board.setItems([[
                "public.utf8-plain-text": "copied on the Mac again", "com.apple.is-remote-clipboard": Data()
            ]])
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            try await library.refreshed()
            #expect(!library.store.items.contains { $0.displayPreviewText == "copied on the Mac again" })
            #expect(library.state.clipboardOfferCount == nil)
        }

        @Test("Only an automatic add updates AutomaticCaptureStatus, persisted across launches")
        func whenPasteIsManualOrUnavailable_thenOnlyAutomaticAddUpdatesStatus() async throws {
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let library = try await MobileTestLibrary(clock: { now })
            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()
            defaults.set(true, for: Setting.addsCopiesOnOpen)

            await library.state.takeClipboardOffer(
                [NSItemProvider(object: "manual paste" as NSString)],
                defaults: defaults
            )
            #expect(library.state.automaticCaptureStatus == .notTried)

            board.items = [["com.copypesto.unsupported": Data([1])]]
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.automaticCaptureStatus == .notTried)

            board.string = "automatic paste"
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.automaticCaptureStatus == .working(now))
            #expect(AutomaticCaptureStatus.load(from: defaults) == .working(now))
        }

        @Test("A concealed clipboard does not mark automatic capture as blocked")
        func whenClipboardIsConcealed_thenAutomaticCaptureStatusStaysUnchanged() async throws {
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let library = try await MobileTestLibrary(clock: { now })
            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()
            defaults.set(true, for: Setting.addsCopiesOnOpen)

            board.setItems([
                [
                    "public.utf8-plain-text": Data("hunter2".utf8),
                    "org.nspasteboard.ConcealedType": Data()
                ]
            ])
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.automaticCaptureStatus == .notTried)
            #expect(AutomaticCaptureStatus.load(from: defaults) == .notTried)
        }

        @Test("A Strict-rejected link still counts as working because iOS permitted reading the clipboard")
        func whenStrictRejectsAutoAddedLink_thenAutomaticCaptureStatusIsWorking() async throws {
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let library = try await MobileTestLibrary(clock: { now })
            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()
            defaults.set(true, for: Setting.addsCopiesOnOpen)
            defaults.set(true, for: Setting.skipSensitiveMedia)
            board.string = "https://pornhub.com/watch"

            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.automaticCaptureStatus == .working(now))
        }

        @Test("Whitespace-only text does not mark automatic capture as blocked")
        func whenClipboardHasWhitespaceOnly_thenAutomaticCaptureStatusIsNotBlocked() async throws {
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let library = try await MobileTestLibrary(clock: { now })
            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()
            defaults.set(true, for: Setting.addsCopiesOnOpen)
            board.string = "   \n  "

            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.automaticCaptureStatus == .notTried)
            #expect(AutomaticCaptureStatus.load(from: defaults) == .notTried)
        }

        @Test("AutomaticCaptureStatus round-trips working, blocked and malformed values")
        func whenAutomaticCaptureStatusRoundTrips_thenValuesSurvive() {
            let date = Date(timeIntervalSince1970: 1_800_000_123)
            let defaults = ThrowawayDefaults.make()

            AutomaticCaptureStatus.working(date).save(to: defaults)
            #expect(AutomaticCaptureStatus.load(from: defaults) == .working(date))

            AutomaticCaptureStatus.blocked(date).save(to: defaults)
            #expect(AutomaticCaptureStatus.load(from: defaults) == .blocked(date))

            #expect(AutomaticCaptureStatus(rawValue: "nonsense") == .notTried)
            #expect(AutomaticCaptureStatus(rawValue: "") == .notTried)
        }

        @Test("toolbar PasteButton hides when clipboard has nothing keepable and clears stale blocked status on paste")
        func whenToolbarPasteEmptyOrSucceeds_thenVisibilityAndBlockedStatusUpdate() async throws {
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let library = try await MobileTestLibrary(clock: { now })
            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()

            library.state.hasSupportedPasteboardContent = true
            await library.state.pasteFromToolbar(
                [], into: nil, assignCollectionOnlyIfUnfiled: true, pasteboard: board, defaults: defaults
            )
            #expect(!library.state.hasSupportedPasteboardContent)

            AutomaticCaptureStatus.blocked(now).save(to: defaults)
            library.state.automaticCaptureStatus = .blocked(now)
            board.string = "fresh paste"
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.hasSupportedPasteboardContent)

            await library.state.pasteFromToolbar(
                [NSItemProvider(object: "fresh paste" as NSString)],
                into: nil, assignCollectionOnlyIfUnfiled: true, pasteboard: board, defaults: defaults
            )
            #expect(!library.state.hasSupportedPasteboardContent)
            #expect(library.state.automaticCaptureStatus == .notTried)
            #expect(AutomaticCaptureStatus.load(from: defaults) == .notTried)

            // Returning with the same already-pasted clipboard keeps Paste hidden until a fresh external copy arrives.
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(!library.state.hasSupportedPasteboardContent)

            board.string = "another external copy"
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.hasSupportedPasteboardContent)
        }

        @Test("only permission denials count as blocked, never generic format errors")
        func whenErrorIsNotPermissionDenial_thenIsPermissionDenialIsFalse() {
            let permission = NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError)
            let cancelled = NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
            let coercion = NSError(domain: "NSItemProviderErrorDomain", code: -1100)
            #expect(AutomaticCaptureStatus.isPermissionDenial(permission))
            #expect(AutomaticCaptureStatus.isPermissionDenial(cancelled))
            #expect(!AutomaticCaptureStatus.isPermissionDenial(coercion))
        }

        @Test("auto-add and taking the clipboard offer use the default paste collection when configured")
        func whenDefaultPasteCollectionConfigured_thenAutoAddAndOfferUseIt() async throws {
            let library = try await MobileTestLibrary()
            let inbox = try #require(library.state.addCollection(named: "Inbox", existing: []))
            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()
            defaults.set(true, for: Setting.addsCopiesOnOpen)
            defaults.set(inbox.id.uuidString, for: Setting.defaultPasteCollectionID)
            board.string = "auto added into inbox"

            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            try await library.refreshed()

            let autoItem = try #require(library.store.items.first { $0.displayPreviewText == "auto added into inbox" })
            #expect(autoItem.collectionID == inbox.id)

            let provider = NSItemProvider(object: "offered into inbox" as NSString)
            await library.state.takeClipboardOffer([provider], defaults: defaults)
            try await library.refreshed()

            let offeredItem = try #require(library.store.items.first { $0.displayPreviewText == "offered into inbox" })
            #expect(offeredItem.collectionID == inbox.id)
        }

        @Test("automatic open capture suppresses empty-clipboard problem notices while manual adds report them")
        func whenAddingNilOrUnreadable_thenOnlyManualReportsEmpty() async throws {
            let library = try await MobileTestLibrary()

            let silent = await library.state.add(nil, reportEmpty: false)
            #expect(!silent)
            #expect(library.state.notice == nil)

            let board = pasteboard()
            let defaults = ThrowawayDefaults.make()
            defaults.set(true, for: Setting.addsCopiesOnOpen)
            board.items = [["com.copypesto.unsupported": Data([0x01, 0x02])]]
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.notice == nil)

            let manual = await library.state.add(nil)
            #expect(!manual)
            #expect(library.state.notice?.text == "There was nothing Pesto can keep.")
        }
    }

    @Suite("ClipCard Equatable, MobileClipboard.write, and importInbox deep link", .serialized)
    @MainActor
    struct MobileScrollAndHandoffTests {
        @Test("ClipCard.Equatable detects analysisPending, byteSize, isPinned, nsfwMode, selection, and language")
        func whenCardInputsChange_thenEquatableDetectsEveryRelevantMutation() {
            let item = ClipboardItem(
                type: .text,
                previewText: "Hello",
                contentHash: "eq-1",
                byteSize: 5,
                deviceID: "test",
                sequenceNumber: 1
            )
            let base = ClipCard(
                item: item, width: 170, collections: [], pickNumber: nil, nsfwMode: .blur,
                revision: ClipCard.Revision(item)
            )
            let same = ClipCard(
                item: item, width: 170, collections: [], pickNumber: nil, nsfwMode: .blur,
                revision: ClipCard.Revision(item)
            )
            #expect(base == same)

            let selected = ClipCard(
                item: item, width: 170, collections: [], pickNumber: 1, nsfwMode: .blur,
                revision: ClipCard.Revision(item)
            )
            #expect(base != selected)

            let renumbered = ClipCard(
                item: item, width: 170, collections: [], pickNumber: 2, nsfwMode: .blur,
                revision: ClipCard.Revision(item)
            )
            #expect(selected != renumbered, "a card that moves up in the order draws its new number")

            let shownNSFW = ClipCard(
                item: item, width: 170, collections: [], pickNumber: nil, nsfwMode: .show,
                revision: ClipCard.Revision(item)
            )
            #expect(base != shownNSFW)

            item.analysisPending = true
            let pending = ClipCard(
                item: item, width: 170, collections: [], pickNumber: nil, nsfwMode: .blur,
                revision: ClipCard.Revision(item)
            )
            #expect(base != pending)
            item.analysisPending = false

            item.byteSize = 42
            let resized = ClipCard(
                item: item, width: 170, collections: [], pickNumber: nil, nsfwMode: .blur,
                revision: ClipCard.Revision(item)
            )
            #expect(base != resized)
            item.byteSize = 5

            item.isPinned = true
            let pinned = ClipCard(
                item: item, width: 170, collections: [], pickNumber: nil, nsfwMode: .blur,
                revision: ClipCard.Revision(item)
            )
            #expect(base != pinned)
            item.isPinned = false

            item.detectedLanguage = "swift"
            let tagged = ClipCard(
                item: item, width: 170, collections: [], pickNumber: nil, nsfwMode: .blur,
                revision: ClipCard.Revision(item)
            )
            #expect(base != tagged)
        }

        @Test("MobileClipboard.write from any call site hides PasteButton and persists consumed change across relaunch")
        func whenMobileClipboardWrites_thenPasteButtonHidesAcrossColdRelaunch() async throws {
            let defaults = ThrowawayDefaults.make()
            let library = try await MobileTestLibrary()
            let board = try #require(UIPasteboard(
                name: UIPasteboard.Name("test.pesto.write.\(UUID().uuidString)"),
                create: true
            ))
            board.string = "external copy"
            await library.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(library.state.hasSupportedPasteboardContent)

            MobileClipboard.write(.text("copied from helper"), protected: false, to: board, defaults: defaults)
            #expect(!library.state.hasSupportedPasteboardContent)

            // Cold relaunch (fresh MobileAppState with same persisted defaults) still knows this changeCount was
            // consumed.
            let relaunched = try await MobileTestLibrary()
            await relaunched.state.clipboardDidBecomeActive(pasteboard: board, defaults: defaults)
            #expect(!relaunched.state.hasSupportedPasteboardContent)
        }

        @Test("AppLink.importInbox opens when unlocked and holds the link when history is locked")
        func whenImportInboxLinkArrives_thenOpensUnlockedOrHoldsWhileLocked() async throws {
            let url = AppLink.url(for: .importInbox)
            let unlocked = try await MobileTestLibrary()
            #expect(unlocked.state.open(url) == .shown)
            #expect(unlocked.state.heldLink == nil)

            let lock = MobileHistoryLock(
                authenticator: StubUserAuthenticator(available: true, grants: false),
                grace: AuthenticationGrace(),
                isEnabled: { true }
            )
            let locked = try await MobileTestLibrary(lock: lock)
            locked.state.lockHistory()
            #expect(locked.state.open(url) == .ignored)
            #expect(locked.state.heldLink == url)
        }
    }
}
