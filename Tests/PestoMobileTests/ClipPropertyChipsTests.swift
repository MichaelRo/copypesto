// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore
@testable import PestoMobile

@Suite("The detail's chip row carries the clip's color, its expiry and its privacy, each reversible from its chip")
@MainActor
struct ClipPropertyChipsTests {
    private func chips(
        mark: ClipMark? = nil, expiresAt: Date? = nil, type: ClipboardType = .text, sensitivityRaw: String? = nil,
        isCoveredByFilter: Bool = false, isConcealed: Bool = false, isCoveredForPrivacy: Bool = false,
        canSetTimedExpiry: Bool = true, canAuthenticate: Bool = true
    )
    -> ClipPropertyChips {
        ClipPropertyChips.make(
            mark: mark, expiresAt: expiresAt, type: type, sensitivityRaw: sensitivityRaw, analysisPending: false,
            isCoveredByFilter: isCoveredByFilter, isConcealed: isConcealed, isCoveredForPrivacy: isCoveredForPrivacy,
            canSetTimedExpiry: canSetTimedExpiry, canAuthenticate: canAuthenticate
        )
    }

    @Test("a plain clip shows the Color chip alone: expiry and privacy appear only once set")
    func whenNothingIsSet_thenOnlyTheColorChipShows() {
        let plain = chips()

        #expect(plain.mark == nil)
        #expect(plain.expiry == nil)
        #expect(plain.privacy == nil)
    }

    @Test("a colored clip's chip names its mark")
    func whenMarked_thenTheChipCarriesTheMark() {
        #expect(chips(mark: .red).mark == .red)
    }

    @Test("a timed expiry shows its date and can be changed or removed from the chip")
    func whenTimed_thenTheChipChangesIt() {
        let deadline = Date(timeIntervalSince1970: 2_000_000_000)
        let timed = chips(expiresAt: deadline)

        #expect(timed.expiry == .at(deadline))
        #expect(timed.changesExpiry)
    }

    @Test(
        "Burn After Paste, which iOS never sets, shows but offers no change; a secret's expiry changes, as on the Mac"
    )
    func whenExpiryIsNotOursToChange_thenTheChipOnlyShowsIt() {
        let burn = chips(expiresAt: .distantPast, canSetTimedExpiry: false)
        #expect(burn.expiry == .burnAfterPaste)
        #expect(!burn.changesExpiry)

        let secret = chips(expiresAt: .now + 60, sensitivityRaw: "password")
        #expect(secret.changesExpiry)
    }

    @Test("a secret the scan's heuristics or the person hid offers Not a Secret, which asks to authenticate")
    func whenAHeuristicSecret_thenTheChipOffersNotASecret() {
        let secret = chips(sensitivityRaw: SensitivityCategory.password.rawValue, isConcealed: true)

        #expect(secret.privacy == .init(kind: .secret, reversal: .notASecret))
    }

    @Test(
        "credentials, no-passcode devices, and shared screens omit Not a Secret; hard matches offer confirmed override"
    )
    func whenNotASecretIsNotOffered_thenTheSecretChipHasNoReversal() {
        let credential = chips(sensitivityRaw: SensitivityCategory.credential.rawValue, isConcealed: true)
        let card = chips(sensitivityRaw: SensitivityCategory.creditCard.rawValue, isConcealed: true)
        let noPasscode = chips(sensitivityRaw: "password", isConcealed: true, canAuthenticate: false)
        let shared = chips(sensitivityRaw: "password", isConcealed: true, isCoveredForPrivacy: true)

        #expect(credential.privacy == .init(kind: .secret, reversal: nil))
        #expect(card.privacy == .init(kind: .secret, reversal: .notASecret))
        #expect(noPasscode.privacy == .init(kind: .secret, reversal: nil))
        #expect(shared.privacy == .init(kind: .secret, reversal: nil))
    }

    @Test("a sensitive clip offers Mark as Not Sensitive both when shown and while blurred, aligned with macOS")
    func whenSensitive_thenTheChipOffersMarkNotSensitiveWhetherShownOrBlurred() {
        let shown = chips(isCoveredByFilter: true)
        let blurred = chips(isCoveredByFilter: true, isConcealed: true)
        let screenShared = chips(isCoveredByFilter: true, isConcealed: true, isCoveredForPrivacy: true)

        #expect(shown.privacy == .init(kind: .sensitive, reversal: .markNotSensitive))
        #expect(blurred.privacy == .init(kind: .sensitive, reversal: .markNotSensitive))
        #expect(screenShared.privacy == .init(kind: .sensitive, reversal: nil))
    }

    @Test("a secret that is also sensitive shows the Secret chip alone")
    func whenSecretAndSensitive_thenSecretWins() {
        let both = chips(sensitivityRaw: "password", isCoveredByFilter: true, isConcealed: true)

        #expect(both.privacy?.kind == .secret)
    }

    @Test("the detail's card draws its mark as the grid does: a wash and a tab on a text, the tab alone on a picture")
    func whenMarked_thenTheDetailCardDrawsTheGridsMark() {
        let plain = MarkStyle.Accessibility(increaseContrast: false, differentiateWithoutColor: false)
        let text = ClipPropertyChips.cardMarkStyle(type: .text, isShown: true, accessibility: plain)
        let picture = ClipPropertyChips.cardMarkStyle(type: .image, isShown: true, accessibility: plain)
        let covered = ClipPropertyChips.cardMarkStyle(type: .text, isShown: false, accessibility: plain)

        #expect(text.showsTint && text.showsTab)
        #expect(!picture.showsTint && picture.showsTab)
        #expect(!covered.showsTint && covered.showsTab, "a covered card never takes the color's wash")
    }

    @Test("a mark set through the card menu's path reaches the chips, and Remove Color takes it off")
    func whenMarkedThroughAppState_thenTheChipsFollow() async throws {
        let library = try await MobileTestLibrary()
        let item = try await library.add("Gate code")

        library.state.setMark(.blue, on: [item])
        #expect(ClipPropertyChips(item: item, state: library.state, isConcealed: false).mark == .blue)

        library.state.setMark(nil, on: [item])
        #expect(ClipPropertyChips(item: item, state: library.state, isConcealed: false).mark == nil)
    }

    @Test("an expiry set from the card menu shows on its chip and the chip's Remove Expiry clears it")
    func whenExpirySetThroughAppState_thenTheChipShowsAndClearsIt() async throws {
        let library = try await MobileTestLibrary()
        let item = try await library.add("Parking until noon")

        library.state.setTimedExpiry(of: item, after: 3600)
        let set = ClipPropertyChips(item: item, state: library.state, isConcealed: false)
        #expect(set.expiry != nil)
        #expect(set.changesExpiry)

        library.state.setTimedExpiry(of: item, after: nil)
        #expect(ClipPropertyChips(item: item, state: library.state, isConcealed: false).expiry == nil)
    }
}
