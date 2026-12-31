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
            #expect(await !reveal.show(id, reason: "test"))
            #expect(!reveal.isShown(id))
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
            await reveal.show(secret, reason: "test")
            reveal.showNSFW(sensitive)
            #expect(reveal.isShown(secret) && reveal.isNSFWShown(sensitive))

            reveal.isScreenCaptured = true
            reveal.showUnderCover(secret)

            #expect(reveal.isContentCovered)
            #expect(!reveal.isShown(secret), "the Show under a cover is not an authenticated Show")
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
            #expect(await reveal.show(id, reason: "test"))
            #expect(reveal.isShown(id))
        }

        @Test("everything shown hides again when Pesto leaves the foreground")
        func whenLeavingTheForeground_thenAllHide() async throws {
            let library = try await MobileTestLibrary()
            let id = UUID()
            await library.state.secretReveal.show(id, reason: "test")
            #expect(library.state.secretReveal.isShown(id))

            library.state.didLeaveForeground()

            #expect(!library.state.secretReveal.isShown(id))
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

            await library.state.secretReveal.show(item.id, reason: "test")
            #expect(!library.state.secretReveal.concealment(for: item, nsfwMode: .blur).isConcealed)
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

            #expect(await !reveal.show([], reason: "empty"))
            #expect(await reveal.show([a, b], reason: "test"))
            #expect(reveal.isShown(a) && reveal.isShown(b))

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
            #expect(!reveal.isShown(a) && !reveal.isShown(b) && !reveal.isNSFWShown(nsfw))

            let genBefore = reveal.hideGeneration
            reveal.hideAll()
            #expect(reveal.hideGeneration == genBefore + 1)

            let blocked = await reveal.show([a, b], reason: "test", allowReveal: { false })
            #expect(!blocked)
            #expect(!reveal.isShown(a) && !reveal.isShown(b))

            let refused = SecretReveal(
                authenticator: StubUserAuthenticator(available: true, grants: false),
                grace: AuthenticationGrace()
            )
            #expect(await !refused.show([a, b], reason: "test"))
            #expect(!refused.isShown(a) && !refused.isShown(b))
        }
    }
}
