// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

/// One clip as a Pesto card: the content is the card, one quiet line of facts at its foot. A tap opens the clip or,
/// when the person chose Copy, copies it (a secret too, without showing it; `CardTap`). A long press opens the menu, a
/// drag hands the content to another app unless the card is covered (ADR 0003).
struct ClipCard: View {
    let item: ClipboardItem
    let width: CGFloat
    var height: CGFloat?
    let collections: [Pinboard]
    var isFocused = false
    var collectionBadge: CardCollectionBadge?
    /// Its place among the picked clips, from 1, or nil when it is not picked.
    var pickNumber: Int?
    var isSelected: Bool {
        pickNumber != nil
    }

    var nsfwMode: NSFWMode = .blur
    var appearance: Appearance = .current()
    var reorder: ReorderContext?
    /// External viewport visibility driven by `UICollectionView` `willDisplay`/`didEndDisplaying` (P2-1). When nil,
    /// falls back to SwiftUI's `onScrollVisibilityChange`.
    var isDisplayed: Bool?
    /// A change saved by the storage actor (a pin, a sync) reaches this context's objects without telling the card,
    /// so the grid hands the fields the card draws from as a value; a new value redraws it.
    var revision: Revision?

    @Environment(MobileAppState.self) var appState
    @Environment(LibraryModel.self) var library
    @Environment(\.pestoAccent) private var accent
    @ScaledMetric(relativeTo: .title3) private var badgeSize: CGFloat = 24
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.pestoCardFill) private var themeCardFill
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.differentiateWithoutColorOverride) private var differentiateWithoutColorOverride
    @Environment(\.pestoSurface) private var surface
    @Environment(\.cardClock) private var cardClock
    @State var media = CardMediaState()
    @State private var isOnScreen = true

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: CardGridLayout.cornerRadius, style: .continuous)
    }

    var concealment: CardConcealment {
        appState.secretReveal.concealment(for: item, nsfwMode: nsfwMode)
    }

    var isCoveredForPrivacy: Bool {
        appState.secretReveal.isCoveredForPrivacy(item.id)
    }

    var face: CardFace {
        cardFace(width: width, height: height)
    }

    func cardFace(width: CGFloat, height: CGFloat? = nil) -> CardFace {
        let metadata = item.metadata
        let pictureSignals = metadata.pictureSignals
        let text: String = switch item.type {
        case .text, .code, .url, .color: item.cardText
        default: ""
        }
        return CardFace.decide(.init(
            type: item.type,
            text: text,
            isConcealed: concealment.isConcealed,
            isSecret: item.sensitivityRaw != nil
                && !isCoveredForPrivacy
                && !concealment.isNSFWBlurred
                && !CardConcealment.waitsForVerdict(
                    type: item.type, analysisPending: item.analysisPending, nsfwMode: nsfwMode
                ),
            isTemplate: item.isTemplate,
            detectedLanguage: item.detectedLanguage,
            entityHint: item.type == .text ? metadata.entityHint : nil,
            pictureAspect: pictureAspect,
            isAnimated: media.picture?.isAnimated ?? false,
            isScreenCapture: ScreenCaptureApps.isCapture(
                sourceBundleID: item.sourceBundleID, signals: pictureSignals
            ),
            hasTransparency: pictureSignals?.hasTransparency == true,
            pixelSize: item.pixelSize,
            cardSize: CGSize(width: width, height: height ?? CardGridLayout.cardHeight(forWidth: width)),
            hasLinkPicture: media.linkPicture != nil,
            hasLinkMetadata: item.ogTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
            isDark: colorScheme == .dark
        ))
    }

    private var pictureAspect: Double? {
        if let pixelSize = item.pixelSize { return Double(pixelSize.width / pixelSize.height) }
        guard let size = media.picture?.image.size, size.height > 0 else { return nil }
        return size.width / size.height
    }

    var body: some View {
        let face = face
        card(face: face, width: width, height: height)
            .contentShape(shape)
            .contentShape(.contextMenuPreview, shape)
            .contentShape(.dragPreview, shape)
            .onTapGesture { tap() }
            .onKeyPress(.return) {
                if library.isSelecting {
                    library.toggleSelection(item.id)
                } else {
                    copy()
                }
                return .handled
            }
            .onKeyPress(.space) {
                guard !library.isSelecting else { return .ignored }
                library.open(item.id)
                return .handled
            }
            .contextMenu {
                CardMenu(card: self)
            } preview: {
                // The preview is hosted apart from the grid, so an observable the face reads (a covered card reads the
                // app state) has to be handed over, or the long press on a hidden clip traps.
                ClipCardMenuPreview(card: self)
                    .environment(appState)
                    .environment(library)
                    .environment(\.peerDeviceNames, appState.peerDeviceNames)
                    .environment(\.sourceAppCatalog, appState.sourceApps)
                    .environment(\.cardClock, cardClock)
            }
            .modifier(CardDragSource(card: self))
            .focusedValue(\.clipCommands, isFocused ? commands : nil)
            .task(id: CardMediaState.Key(
                id: item.id,
                isShown: appState.secretReveal.isShown(item),
                byteSize: item.byteSize,
                contentHash: item.contentHash,
                isConcealed: concealment.isConcealed,
                isPending: item.analysisPending,
                linkPreviews: appearance.linkPreviews,
                allowsLinkPreview: item.type == .url && appearance.linkPreviews ? !appState.showsWelcome : true,
                discards: media.discards
            )) {
                await media.load(
                    item, container: appState.historyContainer, isShown: appState.secretReveal.isShown(item),
                    isConcealed: concealment.isConcealed,
                    mayRetry: { !appState.isHistoryLockedNow() },
                    fetchPreview: { hasImage in
                        await appState.loadLinkPreview(for: item, hasStoredImage: hasImage)
                    }
                )
            }
            .task(id: AnimationKey(
                plays: isOnScreen && !Motion.reduceMotion && !concealment.isConcealed,
                isAnimated: media.isAnimated,
                byteSize: item.byteSize,
                isLinkAnimated: media.isLinkAnimated,
                discards: media.discards
            )) {
                guard isOnScreen, !Motion.reduceMotion, !concealment.isConcealed else { return }
                let id = item.id
                let byteSize = item.byteSize
                let contentHash = item.contentHash
                let container = appState.historyContainer
                await media.animate(
                    decode: {
                        await CardMedia.gifFrames(
                            itemID: id, byteSize: byteSize, container: container, budget: .card
                        )
                    },
                    linkDecode: {
                        await CardMedia.linkGIFFrames(for: id, contentHash: contentHash, budget: .card)
                    }
                )
            }
            .modifier(ConditionalScrollVisibilityModifier(
                tracks: isDisplayed == nil
                    && (media.isAnimated || media.isLinkAnimated || item.metadata.isAnimated == true),
                onChange: { visible in
                    isOnScreen = visible
                    if !visible {
                        media.dropAnimation()
                    }
                }
            ))
            .onChange(of: isDisplayed, initial: true) { _, visible in
                guard let visible else { return }
                isOnScreen = visible
                if !visible {
                    media.dropAnimation()
                }
            }
            .onChange(of: SecretResetKey(item)) { _, _ in
                appState.secretReveal.hide(item.id)
                if item.isNSFW || item.isAlwaysCovered {
                    appState.secretReveal.hideNSFW(item.id)
                }
                if appState.decodedJWT != nil, appState.decodedJWTClipID == item.id {
                    appState.decodedJWT = nil
                }
            }
            .onDisappear {
                media.discardOnDisappear()
            }
            .modifier(CardAccessibility(card: self))
            .accessibilityIdentifier(MobileAccessibilityID.clipCard)
    }

    func card(
        face: CardFace, width: CGFloat, height: CGFloat? = nil, menuMedia: CardMediaState? = nil,
        isMenuPreview: Bool = false
    )
    -> some View {
        let displayedMedia = menuMedia ?? media
        return Color.clear
            .aspectRatio(height.map { width / $0 } ?? CardGridLayout.aspectRatio, contentMode: .fit)
            .overlay {
                ClipCardFace(
                    item: item, face: face, media: displayedMedia, width: width, height: height,
                    revision: revision ?? Revision(item),
                    playsAnimation: CardAnimation.plays(
                        isAnimated: displayedMedia.picture?.animation != nil || displayedMedia.linkAnimation != nil,
                        isOnScreen: isOnScreen,
                        isMenuPreview: isMenuPreview,
                        isConcealed: concealment.isConcealed, reduceMotion: Motion.reduceMotion
                    ),
                    collectionBadge: collectionBadge,
                    showsPersonTitle: concealment.showsPersonTitle
                )
                .environment(\.clipRevision, revision ?? Revision(item))
                .environment(\.cardShowsMarkDot, markStyle(face: face).showsDot)
                .environment(\.cardFootReserve, showsCopyButton && !isMenuPreview ? CardCopyButton.footReserve : 0)
                .environment(
                    \.cardPickReserve,
                    library.isSelecting && !isMenuPreview ? CardPickMark.reserve(for: pickNumber, size: badgeSize) : 0
                )
            }
            .clipShape(shape)
            .background { cardBackground(face: face) }
            // A picture or a color fills the card to its edges: a line of the card's ground keeps the tab apart there.
            .overlay(alignment: .topLeading) {
                if let mark = markDisplay, markStyle(face: face).showsTab {
                    CardMarkTab(display: mark, separator: item.type == .image || item.type == .color ? surface : nil)
                }
            }
            .overlay(alignment: .topTrailing) {
                if library.isSelecting, !isMenuPreview {
                    CardPickMark(number: pickNumber, isRinged: face.reachesFoot, size: badgeSize)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if showsCopyButton, !isMenuPreview {
                    CardCopyButton(onPicture: face.reachesFoot, action: copy)
                }
            }
            .overlay {
                if case .shownSecret = face {
                    shape.strokeBorder(Color.statusWarning.opacity(0.45), lineWidth: 1.25)
                        .padding(1)
                }
            }
            .overlay { shape.strokeBorder(borderColor, lineWidth: ringed ? 2 : 0.75) }
            .overlay {
                if !isMenuPreview {
                    CardFlashOverlay(itemID: item.id, shape: shape, accent: accent)
                }
            }
            .animation(Motion.animation(.pestoQuick), value: ringed)
    }

    private func cardBackground(face: CardFace) -> some View {
        // Keep the shadow directly on the opaque rounded rect (before overlays) so CoreAnimation uses an
        // analytical shadow path instead of rasterizing an offscreen Metal blur pass per card while scrolling.
        shape.fill(cardFill)
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.24 : 0.08), radius: 4, y: 2)
            .overlay {
                if let tint = markTint(face: face) { shape.fill(tint) }
            }
            .overlay {
                if concealment.allowsFootGlow, item.type != .image, CardGlowLayer.shows(on: face) {
                    CardGlowLayer(glow: glow).clipShape(shape)
                }
            }
    }

    var markDisplay: CardMarkDisplay? {
        CardMarkDisplay(
            mark: item.mark,
            differentiateWithoutColor: differentiateWithoutColorOverride ?? differentiateWithoutColor,
            increaseContrast: contrast == .increased
        )
    }

    /// Which parts of the mark this card draws (ADR 0015): a picture, a color and a covered face take the tab alone.
    func markStyle(face: CardFace) -> MarkStyle {
        let kind: MarkCardKind
        let covered: Bool
        switch face {
        case .covered, .shownSecretPicture: (kind, covered) = (.media, true)
        case .shownSecret: (kind, covered) = (.textLike, true)
        case .picture, .linkPicture, .color: (kind, covered) = (.media, false)
        default: (kind, covered) = (.textLike, false)
        }
        return MarkStyle.decide(
            choice: .both, kind: kind, isSelected: isSelected, isCovered: covered,
            accessibility: .init(
                increaseContrast: contrast == .increased,
                differentiateWithoutColor: differentiateWithoutColorOverride ?? differentiateWithoutColor
            )
        )
    }

    private func markTint(face: CardFace) -> Color? {
        guard let markDisplay, markStyle(face: face).showsTint else { return nil }
        let dark = colorScheme == .dark
        return CardMarkDot.fill(markDisplay, dark: dark).opacity(MarkStyle.tintAlpha(dark: dark))
    }

    private var ringed: Bool {
        isSelected || isFocused
    }

    private var borderColor: Color {
        if ringed { return accent }
        return Color.primary.opacity(contrast == .increased ? 0.45 : 0.14)
    }

    /// The source app's color at the card's foot (ADR 0013): the clip's own sampled color, else the one a Mac's catalog
    /// gave for its app.
    private var glow: CardGlow? {
        let isDark = colorScheme == .dark
        let theme = AppTheme.resolve(light: appearance.themeRaw, dark: appearance.darkThemeRaw, isDark: isDark)
        return Self.glow(
            for: item, apps: appState.sourceApps, themeAccentHex: theme.accentHex(dark: isDark), isDark: isDark,
            increaseContrast: contrast == .increased, isSelected: isSelected
        )
    }

    static func glow(
        for item: ClipboardItem, apps: SourceAppCatalogStore?, themeAccentHex: String? = nil, isDark: Bool,
        increaseContrast: Bool, isSelected: Bool
    )
    -> CardGlow? {
        let look = item.sourceAppLook
        let hex = look.colorHex ?? apps?.entry(for: look.bundleID)?.colorHex
        return CardGlow.decide(
            colorHex: hex, themeAccentHex: themeAccentHex, isDark: isDark, isGlass: false,
            increaseContrast: increaseContrast, isSelected: isSelected
        )
    }

    /// As the Mac's card on a solid shelf: opaque white on a light ground, white at 10 percent on a dark one.
    private var cardFill: Color {
        themeCardFill ?? (colorScheme == .dark ? Color.white.opacity(0.10) : .white)
    }

    private var commands: ClipCommandActions {
        ClipCommandActions(
            isPinned: item.isPinned,
            copy: copy,
            togglePin: togglePin,
            delete: { library.pendingDelete = item.id }
        )
    }

    func copy() {
        Task {
            guard await appState.copyAsync(item) else { return }
            library.didCopy(item.id)
            Announcer.announce(String(localized: "Copied"))
        }
    }

    func togglePin() {
        let id = item.id
        Task { await appState.togglePin(id) }
    }

    func delete() {
        let id = item.id
        Task { await appState.delete([id]) }
    }

    @discardableResult
    func moveInCollection(relativeTo neighbor: UUID, side: CollectionReorder.Side, collectionID: UUID) -> Bool {
        guard !appState.isHistoryLockedNow(),
              !appState.secretReveal.isContentCovered,
              library.collectionIDForReordering == collectionID else { return false }
        return appState.reorderCollectionClip(item.id, relativeTo: neighbor, side: side, in: library)
    }

    func show() {
        let id = item.id
        if isCoveredForPrivacy { return appState.secretReveal.showUnderCover(id) }
        if concealment.isNSFWBlurred {
            appState.secretReveal.showNSFW(id)
            return
        }
        if item.sensitivityRaw != nil {
            Task { await appState.secretReveal.show(item, reason: String(localized: "Show the hidden clip")) }
        }
    }

    func hide() {
        appState.secretReveal.hide(item.id)
        appState.secretReveal.hideNSFW(item.id)
    }

    func share() {
        guard library.sharing == nil,
              appState.canCopy(item),
              !concealment.isConcealed,
              item.sensitivityRaw == nil,
              !item.analysisPending,
              let content = ClipContent.of(item) else { return }
        Task {
            let prepared = await ClipShare.prepare(content)
            guard !item.isDeleted, appState.canCopy(item), item.sensitivityRaw == nil, !item.analysisPending else {
                for url in prepared.files {
                    try? FileManager.default.removeItem(at: url)
                }
                return
            }
            library.sharing = prepared
        }
    }

    private struct AnimationKey: Equatable {
        let plays: Bool
        let isAnimated: Bool
        let byteSize: Int
        let isLinkAnimated: Bool
        let discards: Int
    }
}

extension ClipCard {
    struct ReorderContext: Equatable {
        let collectionID: UUID
        let earlierID: UUID?
        let laterID: UUID?
    }

    struct Appearance: Equatable {
        let themeRaw: String
        let darkThemeRaw: String
        let linkPreviews: Bool
        var tapAction = CardTapAction.copy

        static func current(in defaults: UserDefaults = AppDefaults.store) -> Appearance {
            Appearance(
                themeRaw: defaults.value(for: Setting.appTheme),
                darkThemeRaw: defaults.value(for: Setting.appThemeDark),
                linkPreviews: defaults.value(for: Setting.linkPreviews),
                tapAction: CardTapAction(stored: defaults.value(for: Setting.cardTapAction))
            )
        }
    }

    private struct SecretResetKey: Equatable {
        let contentHash: String
        let sensitivityRaw: String?
        let isNSFW: Bool
        let isAlwaysCovered: Bool

        init(_ item: ClipboardItem) {
            contentHash = item.contentHash
            sensitivityRaw = item.sensitivityRaw
            isNSFW = item.isNSFW
            isAlwaysCovered = item.isAlwaysCovered
        }
    }

    struct Revision: Equatable {
        let isPinned: Bool
        let pinnedHotkeyIndex: Int?
        let collectionID: UUID?
        let isRemote: Bool
        let syncOrigin: String?
        let timestamp: Date
        let expiresAt: Date?
        let analysisPending: Bool
        let isNSFW: Bool
        let contentHash: String
        let sensitivityRaw: String?
        let byteSize: Int
        let pixelWidth: Int?
        let pixelHeight: Int?
        let detectedLanguage: String?
        let metadataNonce: Data?
        let customTitle: String?

        init(_ item: ClipboardItem) {
            isPinned = item.isPinned
            pinnedHotkeyIndex = item.pinnedHotkeyIndex
            collectionID = item.collectionID
            isRemote = item.isRemote
            syncOrigin = item.syncOrigin
            timestamp = item.timestamp
            expiresAt = item.expiresAt
            analysisPending = item.analysisPending
            isNSFW = item.isNSFW
            contentHash = item.contentHash
            sensitivityRaw = item.sensitivityRaw
            byteSize = item.byteSize
            pixelWidth = item.pixelWidth
            pixelHeight = item.pixelHeight
            detectedLanguage = item.detectedLanguage
            metadataNonce = item.metadataNonce
            customTitle = item.customTitle
        }
    }
}

extension ClipCard: Equatable {
    nonisolated static func == (lhs: ClipCard, rhs: ClipCard) -> Bool {
        MainActor.assumeIsolated { sameInputs(lhs, rhs) }
    }

    private static func sameInputs(_ lhs: ClipCard, _ rhs: ClipCard) -> Bool {
        lhs.item === rhs.item
            && lhs.width == rhs.width
            && lhs.height == rhs.height
            && lhs.isFocused == rhs.isFocused
            && lhs.collectionBadge == rhs.collectionBadge
            && lhs.pickNumber == rhs.pickNumber
            && lhs.nsfwMode == rhs.nsfwMode
            && lhs.appearance == rhs.appearance
            && lhs.reorder == rhs.reorder
            && lhs.isDisplayed == rhs.isDisplayed
            && lhs.revision == rhs.revision
    }
}

/// Observes `library.copyCount` outside `LibraryGrid.body` so tapping a card to copy triggers haptic feedback without
/// re-evaluating the entire grid (I4).
struct CopyFeedbackBridge: View {
    @Environment(LibraryModel.self) private var library

    var body: some View {
        Color.clear
            .sensoryFeedback(.success, trigger: library.copyCount)
    }
}

/// Observes `library.flashedClipID` inside a leaf overlay so tapping one card to copy never re-runs `LibraryGrid.body`
/// or diffs sibling cards (I4).
private struct CardFlashOverlay: View {
    let itemID: UUID
    let shape: RoundedRectangle
    let accent: Color
    @Environment(LibraryModel.self) private var library

    var body: some View {
        let flashed = library.flashedClipID == itemID
        shape.strokeBorder(flashed ? accent : .clear, lineWidth: flashed ? 2 : 0)
            .allowsHitTesting(false)
            .animation(Motion.animation(.pestoQuick), value: flashed)
    }
}

/// Attaches `.onScrollVisibilityChange` only to animated GIF cards (~5% of clips) instead of every card in the grid
/// (I1).
private struct ConditionalScrollVisibilityModifier: ViewModifier {
    let tracks: Bool
    let onChange: (Bool) -> Void

    func body(content: Content) -> some View {
        // Keep `content` unconditionally stable so animated link previews flipping `tracks` false -> true never
        // tear down and recreate the card subtree or cancel in-flight media loads.
        content.background {
            if tracks {
                Color.clear.onScrollVisibilityChange(threshold: 0.01, onChange)
            }
        }
    }
}
