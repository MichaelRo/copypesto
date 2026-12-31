// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore
@testable import PestoMobile

extension MobilePasteboardGlobals {
    @Suite("Showing a hidden clip")
    @MainActor
    struct SecretRevealTests {
        private let secret = "ghp_8fK2mQ9xLr4TzW7nB1vC6yH3sJ5dE0aGpU2i"

        @Test("Show asks first, and a refusal keeps the clip hidden")
        func whenAuthenticationFails_thenTheClipStaysHidden() async {
            let reveal = SecretReveal(
                authenticator: StubUserAuthenticator(available: true, grants: false), grace: AuthenticationGrace()
            )
            let id = UUID()
            #expect(await !reveal.show(id, contentHash: "a", reason: "test"))
            #expect(!reveal.isShown(id, contentHash: "a"))
        }

        @Test("a locked collection opens only after authentication, and closes with everything shown (ADR 0003)")
        func whenACollectionIsOpened_thenItClosesWithHideAll() async {
            let id = UUID()
            let refused = SecretReveal(
                authenticator: StubUserAuthenticator(available: true, grants: false), grace: AuthenticationGrace()
            )
            #expect(await !refused.openCollection(id, reason: "test"))
            #expect(refused.collectionLock(locked: id.uuidString).isOpen(id) == false)
            let reveal = SecretReveal(
                authenticator: StubUserAuthenticator(available: true, grants: true), grace: AuthenticationGrace()
            )
            #expect(await reveal.openCollection(id, reason: "test"))
            #expect(reveal.collectionLock(locked: id.uuidString).isOpen(id))
            reveal.hideAll()
            #expect(!reveal.collectionLock(locked: id.uuidString).isOpen(id))
        }

        @Test("a Show made before a cover went up is forgotten, so the cover's own Show opens no secret (ADR 0003)")
        func whenACoverRises_thenWhatWasShownHidesAgain() async {
            let reveal = SecretReveal(
                authenticator: StubUserAuthenticator(available: true, grants: true), grace: AuthenticationGrace(),
                coversWhileCaptured: true
            )
            let secret = UUID()
            let sensitive = UUID()
            await reveal.show(secret, contentHash: "a", reason: "test")
            reveal.showNSFW(sensitive)
            #expect(reveal.isShown(secret, contentHash: "a") && reveal.isNSFWShown(sensitive))

            reveal.isScreenCaptured = true
            reveal.showUnderCover(secret)

            #expect(reveal.isContentCovered)
            #expect(!reveal.isShown(secret, contentHash: "a"), "the Show under a cover is not an authenticated Show")
            #expect(!reveal.isNSFWShown(sensitive))
        }

        @Test("inside the authentication window Show does not ask again")
        func whenGraceIsOpen_thenShowDoesNotAsk() async {
            let grace = AuthenticationGrace()
            grace.record()
            let reveal = SecretReveal(
                authenticator: StubUserAuthenticator(available: true, grants: false),
                grace: grace
            )
            let id = UUID()
            #expect(await reveal.show(id, contentHash: "a", reason: "test"))
            #expect(reveal.isShown(id, contentHash: "a"))
        }

        @Test("everything shown hides again when Pesto leaves the foreground")
        func whenLeavingTheForeground_thenAllHide() async throws {
            let library = try await MobileTestLibrary()
            let id = UUID()
            await library.state.secretReveal.show(id, contentHash: "a", reason: "test")
            #expect(library.state.secretReveal.isShown(id, contentHash: "a"))

            library.state.didLeaveForeground()

            #expect(!library.state.secretReveal.isShown(id, contentHash: "a"))
        }

        @Test("a secret is covered until shown, its row says only its mask, and Copy still writes the real text")
        func whenASecretIsAdded_thenItIsCoveredButCopyable() async throws {
            let library = try await MobileTestLibrary()
            try await library.service.ingest(#require(ClipCapture.text(secret)))
            let item = try await library.settle()
            #expect(item.sensitivityRaw != nil)

            let covered = library.state.secretReveal.concealment(for: item, nsfwMode: .blur)
            #expect(covered.isConcealed)
            #expect(!covered.allowsHoverDetail && !covered.allowsQuickLook && !covered.allowsAIActions)
            let summary = ClipSummary.make(item, concealment: covered)
            #expect(summary.isCovered)
            #expect(!summary.title.contains(secret))

            #expect(library.state.copy(item))
            #expect(AppPasteboard.general.string == secret)

            await library.state.secretReveal.show(item, reason: "test")
            #expect(!library.state.secretReveal.concealment(for: item, nsfwMode: .blur).isConcealed)
        }

        @Test("text a sync puts into a shown secret was never shown, with no card on screen to hide it (ADR 0003)")
        func whenAShownSecretGetsNewText_thenItIsHiddenWithoutACard() async throws {
            let library = try await MobileTestLibrary()
            try await library.service.ingest(#require(ClipCapture.text(secret)))
            let item = try await library.settle()
            await library.state.secretReveal.show(item, reason: "test")
            #expect(!library.state.secretReveal.concealment(for: item, nsfwMode: .blur).isConcealed)

            item.contentHash = "synced-in-new-text"

            #expect(!library.state.secretReveal.isShown(item))
            #expect(library.state.secretReveal.concealment(for: item, nsfwMode: .blur).isConcealed)
            #expect(
                !library.state.secretReveal.isShownNow(item.id, in: library.store),
                "a drop started before the change"
            )
        }

        @Test("a shown secret's text is read only while the store still holds the text that was shown (ADR 0003)")
        func whenTheStoreHoldsNewerText_thenItIsNotRead() async throws {
            let library = try await MobileTestLibrary()
            try await library.service.ingest(#require(ClipCapture.text(secret)))
            let item = try await library.settle()
            let container = try #require(library.state.historyContainer)

            #expect(await ClipContent.payload(
                itemID: item.id, contentHash: item.contentHash, container: container
            ) == Data(secret.utf8))
            #expect(await ClipContent.payload(
                itemID: item.id, contentHash: "shown before a sync", container: container
            ) == nil)
        }

        @Test("Show covers the text the person asked about, not text that arrived during Face ID")
        func whenTextChangesDuringAuthentication_thenTheNewTextStaysHidden() async {
            let reveal = SecretReveal(
                authenticator: StubUserAuthenticator(available: true, grants: true), grace: AuthenticationGrace()
            )
            let id = UUID()
            #expect(await reveal.show(id, contentHash: "asked-about", reason: "test"))
            #expect(reveal.isShown(id, contentHash: "asked-about"))
            #expect(!reveal.isShown(id, contentHash: "arrived-later"))
        }

        @Test("a lock during the Face ID prompt wins over a single Show")
        func whenPestoLocksDuringAuthentication_thenTheClipStaysHidden() async {
            let prompt = PromptedReveal()
            let reveal = SecretReveal(
                authenticator: LockingAuthenticator { prompt.reveal?.hideAll() }, grace: AuthenticationGrace()
            )
            prompt.reveal = reveal
            let id = UUID()
            #expect(await !reveal.show(id, contentHash: "a", reason: "test"))
            #expect(!reveal.isShown(id, contentHash: "a"))
        }

        @Test("an explicit clip can be revealed on iOS and blurs again on Hide or leaving the foreground")
        func whenNSFWClipIsShown_thenItUncoversUntilHiddenOrForeground() async throws {
            let library = try await MobileTestLibrary()
            let item = try await library.add("explicit pic")
            item.isNSFW = true

            #expect(library.state.secretReveal.concealment(for: item, nsfwMode: .blur).isConcealed)
            #expect(library.state.secretReveal.concealment(for: item, nsfwMode: .blur).isNSFWBlurred)

            library.state.secretReveal.showNSFW(item.id)
            #expect(library.state.secretReveal.isNSFWShown(item.id))
            #expect(!library.state.secretReveal.concealment(for: item, nsfwMode: .blur).isConcealed)

            library.state.secretReveal.hideNSFW(item.id)
            #expect(!library.state.secretReveal.isNSFWShown(item.id))
            #expect(library.state.secretReveal.concealment(for: item, nsfwMode: .blur).isConcealed)

            library.state.secretReveal.showNSFW(item.id)
            library.state.didLeaveForeground()
            #expect(!library.state.secretReveal.isNSFWShown(item.id))
            #expect(library.state.secretReveal.concealment(for: item, nsfwMode: .blur).isConcealed)
        }

        @Test("a pending image waits behind the cover in every filter mode while its text is read (ADR 0003)")
        func whenImageAnalysisPending_thenPendingCoverHoldsInEveryNSFWMode() async throws {
            let library = try await MobileTestLibrary()
            let item = try await library.add("pending-gif")
            item.typeRaw = ClipboardType.image.rawValue
            item.analysisPending = true

            #expect(library.state.secretReveal.concealment(for: item, nsfwMode: .blur).isConcealed)
            #expect(library.state.secretReveal.concealment(for: item, nsfwMode: .hide).isConcealed)
            #expect(library.state.secretReveal.concealment(for: item, nsfwMode: .show).isConcealed)
            item.analysisPending = false
            #expect(!library.state.secretReveal.concealment(for: item, nsfwMode: .show).isConcealed)
        }

        @Test("multi-select show reveals several secrets after one authentication and hides all on hide or background")
        func whenBulkShowRuns_thenRevealsAllOrNoneAndHidesCleanly() async {
            let auth = StubUserAuthenticator(available: true, grants: true)
            let reveal = SecretReveal(authenticator: auth, grace: AuthenticationGrace())
            let a = UUID(), b = UUID(), nsfw = UUID(), covered = UUID()

            #expect(await !reveal.show([:], reason: "empty"))
            #expect(await reveal.show([a: "a", b: "b"], reason: "test"))
            #expect(reveal.isShown(a, contentHash: "a") && reveal.isShown(b, contentHash: "b"))

            var upgraded: [UUID] = []
            reveal.onShowNSFW = { upgraded.append($0) }
            reveal.showNSFW([nsfw])
            #expect(reveal.isNSFWShown(nsfw))
            #expect(upgraded == [nsfw])

            reveal.isHiddenByHand = true
            reveal.showUnderCover([covered])
            #expect(!reveal.isCoveredForPrivacy(covered))
            reveal.hideUnderCover([covered])
            #expect(reveal.isCoveredForPrivacy(covered))

            reveal.hide([a, b])
            reveal.hideNSFW([nsfw])
            #expect(reveal.shown.isEmpty && !reveal.isNSFWShown(nsfw))

            let genBefore = reveal.hideGeneration
            reveal.hideAll()
            #expect(reveal.hideGeneration == genBefore + 1)

            let blocked = await reveal.show([a: "a", b: "b"], reason: "test", allowReveal: { false })
            #expect(!blocked)
            #expect(reveal.shown.isEmpty)

            let refused = SecretReveal(
                authenticator: StubUserAuthenticator(available: true, grants: false),
                grace: AuthenticationGrace()
            )
            #expect(await !refused.show([a: "a", b: "b"], reason: "test"))
            #expect(refused.shown.isEmpty)
        }
    }
}

@MainActor
private final class PromptedReveal {
    var reveal: SecretReveal?
}

/// Grants the request, after whatever happens while its prompt is up.
private struct LockingAuthenticator: UserAuthenticating {
    let whilePrompting: @MainActor @Sendable () -> Void

    func canAuthenticate() -> Bool {
        true
    }

    func authenticate(reason _: String) async -> Bool {
        await whilePrompting()
        return true
    }
}
