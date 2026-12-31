// SPDX-License-Identifier: MIT
import Foundation
import Observation
import PestoCore

/// Which hidden clips the person has shown (ADR 0003). Show asks for Face ID, Touch ID or the passcode unless the
/// shared `AuthenticationGrace` window is open; everything shown hides again when Pesto leaves the foreground.
@MainActor
@Observable
final class SecretReveal {
    /// Each shown clip with the content hash it had when it was shown: text that a sync or an edit put in its place was
    /// never shown, also while its card is off screen and cannot hide it.
    private(set) var shown: [UUID: String] = [:]
    /// The Mac's screen-share cover (ADR 0003, ADR 0020): `ContentCover` over a recording, mirroring or AirPlay that
    /// iOS reports for the scene, with the Mac's setting; Hide Clip Contents covers by hand and is not saved.
    var isScreenCaptured = false {
        didSet { forgetShowsUnlessCovered() }
    }

    var coversWhileCaptured: Bool {
        didSet { forgetShowsUnlessCovered() }
    }

    var isHiddenByHand = false {
        didSet { forgetShowsUnlessCovered() }
    }

    private(set) var shownUnderCover: Set<UUID> = []
    private(set) var shownNSFW: Set<UUID> = []
    /// Incremented whenever `hideAll()` runs so an in-flight biometric prompt cannot reveal stale pre-background clips.
    private(set) var hideGeneration = 0
    /// Locked collections opened since the app last left the foreground or locked (ADR 0003).
    private(set) var openedCollections: Set<UUID> = []
    @ObservationIgnored private let authenticator: any UserAuthenticating
    @ObservationIgnored private let grace: AuthenticationGrace

    init(
        authenticator: any UserAuthenticating = UserAuthenticator.current, grace: AuthenticationGrace = .shared,
        coversWhileCaptured: Bool = AppDefaults.store.value(for: Setting.screenSharingPrivacy)
    ) {
        self.authenticator = authenticator
        self.grace = grace
        self.coversWhileCaptured = coversWhileCaptured
    }

    var isContentCovered: Bool {
        ContentCover.isCovered(manual: isHiddenByHand, settingOn: coversWhileCaptured, shareDetected: isScreenCaptured)
    }

    /// As the Mac's Show on a covered card: no authentication, until the cover lifts and comes back.
    func isCoveredForPrivacy(_ id: UUID) -> Bool {
        isContentCovered && !shownUnderCover.contains(id)
    }

    func showUnderCover(_ id: UUID) {
        if isContentCovered { shownUnderCover.insert(id) }
    }

    func showUnderCover(_ ids: [UUID]) {
        if isContentCovered { shownUnderCover.formUnion(ids) }
    }

    func hideUnderCover(_ ids: [UUID]) {
        shownUnderCover.subtract(ids)
    }

    /// Told when the content cover goes up, so what was opened in a sheet from a hidden clip closes with it.
    @ObservationIgnored var coverWasRaised: (@MainActor () -> Void)?
    /// Told when the person explicitly reveals a blurred sensitive clip, so a deferred GIF can upgrade on demand.
    @ObservationIgnored var onShowNSFW: (@MainActor (UUID) -> Void)?

    /// Whether the content cover was up at the last change, so only the moment it goes up forgets what was shown.
    @ObservationIgnored private var wasCovered = false

    /// What was Shown before a cover went up stays hidden when the cover's own Show (no authentication) opens the
    /// clip: that Show is for a covered clip, not a secret (ADR 0003: a Show lasts until Hide, the card off-screen,
    /// the History Lock or a cover).
    private func forgetShowsUnlessCovered() {
        let covered = isContentCovered
        if covered, !wasCovered {
            shown = [:]
            shownNSFW = []
            hideGeneration &+= 1
        }
        wasCovered = covered
        if covered { coverWasRaised?() }
        if !covered, !shownUnderCover.isEmpty { shownUnderCover = [] }
    }

    var canAuthenticate: Bool {
        authenticator.canAuthenticate()
    }

    func isShown(_ item: ClipboardItem) -> Bool {
        isShown(item.id, contentHash: item.contentHash)
    }

    func isShown(_ id: UUID, contentHash: String) -> Bool {
        shown[id] == contentHash
    }

    /// For an answer given later (a drop, a load), when the clip may have changed since the question.
    func isShownNow(_ id: UUID, in store: HistoryStore?) -> Bool {
        store?.item(for: id).map(isShown) ?? false
    }

    @discardableResult
    func show(_ item: ClipboardItem, reason: String) async -> Bool {
        await show(item.id, contentHash: item.contentHash, reason: reason)
    }

    @discardableResult
    func show(_ id: UUID, contentHash: String, reason: String) async -> Bool {
        await show([id: contentHash], reason: reason)
    }

    @discardableResult
    func show(_ clips: [UUID: String], reason: String, allowReveal: @MainActor () -> Bool = { true }) async -> Bool {
        guard !clips.isEmpty else { return false }
        let generation = hideGeneration
        let permitted = await HiddenClipReveal.permitted(
            isHidden: true, using: authenticator, reason: reason, grace: grace
        )
        guard permitted, hideGeneration == generation, allowReveal() else { return false }
        shown.merge(clips) { _, new in new }
        return true
    }

    /// The same question Show asks, for an action that reads a hidden clip without showing it (Decode JWT).
    /// Pass `requireFresh: true` for high-impact actions that must not reuse the grace window (ADR 0003).
    func authenticate(reason: String, requireFresh: Bool = false) async -> Bool {
        if requireFresh {
            guard authenticator.canAuthenticate() else { return false }
            return await grace.verify(using: authenticator, reason: reason, requireFresh: true)
        }
        return await HiddenClipReveal.permitted(isHidden: true, using: authenticator, reason: reason, grace: grace)
    }

    func openCollection(_ id: UUID, reason: String) async -> Bool {
        guard await authenticate(reason: reason) else { return false }
        openedCollections.insert(id)
        return true
    }

    func closeCollection(_ id: UUID) {
        openedCollections.remove(id)
    }

    func collectionLock(locked stored: String) -> CollectionLock {
        CollectionLock(locked: LockedCollections.ids(from: stored), opened: openedCollections)
    }

    func isNSFWShown(_ id: UUID) -> Bool {
        shownNSFW.contains(id)
    }

    func showNSFW(_ id: UUID) {
        shownNSFW.insert(id)
        onShowNSFW?(id)
    }

    func showNSFW(_ ids: [UUID]) {
        for id in ids {
            shownNSFW.insert(id)
            onShowNSFW?(id)
        }
    }

    func hideNSFW(_ id: UUID) {
        shownNSFW.remove(id)
    }

    func hideNSFW(_ ids: [UUID]) {
        shownNSFW.subtract(ids)
    }

    func hide(_ id: UUID) {
        if shown[id] != nil { shown[id] = nil }
    }

    func hide(_ ids: [UUID]) {
        ids.forEach(hide)
    }

    func hideAll() {
        hideGeneration += 1
        openedCollections = []
        if !shown.isEmpty { shown = [:] }
        if !shownUnderCover.isEmpty { shownUnderCover = [] }
        if !shownNSFW.isEmpty { shownNSFW = [] }
    }

    /// A picture still being judged waits behind its placeholder while the content filter is on, so an explicit
    /// picture or GIF never flashes before screening finishes (ADR 0006).
    func concealment(for item: ClipboardItem, nsfwMode: NSFWMode = .current()) -> CardConcealment {
        CardConcealment(
            item: item,
            nsfwMode: nsfwMode,
            screenShare: isCoveredForPrivacy(item.id),
            nsfwShown: isNSFWShown(item.id),
            secretShown: isShown(item)
        )
    }
}
