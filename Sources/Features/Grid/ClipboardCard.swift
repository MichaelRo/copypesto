// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// swiftlint:disable:next type_body_length
struct ClipboardCard: View {
    @Environment(\.pestoAccent) var accent
    @Environment(\.pestoSurface) var surface
    @Environment(\.colorSchemeContrast) var contrast
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.layoutDirection) var layoutDirection
    @Environment(\.accessibilityDifferentiateWithoutColor) var systemDifferentiateWithoutColor
    @Environment(\.differentiateWithoutColorOverride) var differentiateWithoutColorOverride
    @Environment(\.cardActions) var actions
    @Environment(\.cardDragCoordinator) var dragCoordinator
    let item: ClipboardItem
    var isFocused: Bool = false
    var focusAnchor: CardMenuAnchor?
    var shortcutNumber: Int?
    var revealsDetail: Bool = false
    var detailSuppressed: Bool = false
    var scrollState: ShelfScrollState?
    /// `true` when this card is part of the active multi-select for stack creation.
    var isSelected: Bool = false
    var showRequest: ShowRequest?
    var isFlashing = false
    /// Slots already registered by another process; shown as disabled in the picker.
    var unavailableHotkeySlots: Set<Int> = []
    /// When `true`, card content is blurred (screen-sharing privacy mode is active).
    var isPrivacyBlurred: Bool = false
    /// Available collections for the "Move to Collection" context menu submenu.
    var availableCollections: [CollectionRef] = []
    /// A hidden clip revealed from outside the card (Return on the keyboard-focused card).
    var revealedFromOutside = false
    /// A secret clip revealed from outside the card (e.g. Clip Details window).
    var secretRevealedFromOutside = false
    /// False while the history is locked: a locked shelf must not go out and fetch pages.
    var previewsAllowed = true
    var mayFetchPreview: @MainActor @Sendable () -> Bool = { true }
    /// Live fulfillment-time policy evaluated when an external app requests a dragged clip's bytes (returns `nil` if
    /// History Lock or screen-share cover engaged mid-drag).
    var resolveDragPolicy: (@MainActor @Sendable () -> SealedClipLoader.Policy?)?
    /// Bumped by the shelf when a shown secret must hide: it closed, the history locked or the contents were covered.
    var hideSecretsGeneration = 0
    /// False on a Mac that cannot authenticate: a hidden clip cannot be shown there, so Show is not offered. Pasting it
    /// still writes the real text.
    var canRevealHidden = true
    /// True when a shelf suggestion targets this clip, highlighting it with an accent ring.
    var isSuggested = false
    var showsFirstCopyTime = false
    var inCollection = false
    var isPinned = false
    var isRemote = false
    var analysisPending = false
    var byteSize = 0
    var detectedLanguage: String?
    var settings: CardSettings = .current()

    /// Files of a file clip that are gone, read off the main thread (see `FileClip.missing(inText:)`).
    @State var missingFileCount = 0
    @State var rawHover = CardHoverTracker()
    @State var isHovered = false
    @State var thumbnail: NSImage?
    @State var thumbnailBackdrop: NSImage?
    @State var thumbnailIsAnimated = false
    /// The clip's size when `thumbnail` was made (a still that becomes its GIF has another).
    @State var thumbnailByteSize = 0
    @State var urlOGImage: NSImage?
    @State var urlOGImageIsAnimated = false
    @State var urlFavicon: NSImage?
    @State var showDetailPopover = false
    @State var detailSpent = false
    /// The card scrolls, so it takes the pointer and stays open while the pointer crosses to it or is on it.
    @State var detailScrolls = false
    @State var detailCopiesText = false
    @State var pointerInDetail = false
    @State var detailHeld = false
    @State var graceTask: Task<Void, Never>?
    @State var hoverTask: Task<Void, Never>?
    @State var isRenamingTitle = false
    @State var renameText = ""
    @FocusState var renameFieldFocused: Bool
    @State var showNotePopover = false
    @State var noteText = ""
    @State var showTagPopover = false
    @State var tagText = ""
    @State var suppressNextSingleClick = false
    @State var menuToken = UUID()
    @State var isNSFWRevealed = false
    @State var revealedSecret: HiddenClipReveal.RevealedClip?
    @State var decodedJWT: JWTDecodeResult?
    @Environment(\.modelContext) var modelContext
    @Environment(\.clipEditor) var clipEditor: ClipEditor?

    private static let cardCornerRadius: CGFloat = 12
    var nsfwMode: NSFWMode {
        NSFWMode(rawValue: nsfwModeRaw) ?? .blur
    }

    var hoverArmed: Bool {
        scrollState?.pointerHasMoved ?? true
    }

    /// The pointer resting where the shelf opened is not a hover: otherwise the card under it lifts, brightens and
    /// plays as if it were the focused one.
    var isPointed: Bool {
        DetailPopoverPolicy.hoverCounts(hovered: isHovered, pointerMoved: hoverArmed)
    }

    private var autoPlayAllowed: Bool {
        scrollState?.autoPlayAllowed ?? AnimatedImageSettings.autoPlayAllowed
    }

    var isScrolling: Bool {
        scrollState?.isScrolling ?? false
    }

    /// A pointer resting while cards slide under it must not lift each one in turn.
    private var isLifted: Bool {
        DetailPopoverPolicy.isLifted(
            hovered: isHovered, pointerMoved: hoverArmed, scrolling: isScrolling, focused: isFocused
        )
    }

    var body: some View {
        RenderProbe.timed("CardBodyUs") {
            if previewsAllowed {
                registerMenuProvider()
            } else {
                focusAnchor?.unregisterProvider(for: item.id, token: menuToken)
            }
            return bodyContent
        }
    }

    var cardWithModifiers: some View {
        let blurred = isBlurredAsSensitive
        let covered = isCoveredForPrivacy
        let concealed = covered || blurred
        let (label, value): (String, String) = if concealed {
            {
                let cover = coverFacts
                return (covered ? cover.spokenLabel : cover.contentFilteredSpokenLabel, cover.spokenValue)
            }()
        } else {
            {
                let ax = accessibility
                return (ax.label, ax.value)
            }()
        }
        return popoverCard
            .renderProbe("ClipboardCard")
            .modifier(CardClickGestures(
                onClick: actions.click.map { click in
                    { gesture in
                        if gesture == .single, suppressNextSingleClick {
                            suppressNextSingleClick = false
                            return
                        }
                        click(item, gesture)
                    }
                },
                isFlashing: isFlashing
            ))
            // On the card itself, not on the body that shows the secret: covering and uncovering swaps the drag
            // branch below, which rebuilds that body, and a hook there hid the text the moment it was shown.
            .onDisappear {
                rawHover.reset()
                if isHovered { isHovered = false }
                releaseOffscreenThumbnail()
                hideSecret()
                isRenamingTitle = false
            }
            .onChange(of: hideSecretsGeneration) {
                hideSecret(notify: false)
                isRenamingTitle = false
            }
            .onChange(of: previewsAllowed) { _, allowed in
                if !allowed { releaseOffscreenThumbnail() }
            }
            .onChange(of: isPrivacyBlurred) { _, covered in
                if covered {
                    hideSecret()
                    hideAgain()
                    isRenamingTitle = false
                }
            }
            // The shelf clears what it revealed when it closes; a card that was shown by its own click must follow.
            .modifier(ShowRequestReceiver(request: showRequest, itemID: item.id, perform: showShortcut))
            .onChange(of: revealedFromOutside) { _, outside in
                if !outside { isNSFWRevealed = false }
            }
            .onChange(of: secretRevealedFromOutside, initial: true) { _, outside in
                if outside, revealedSecret == nil, item.sensitivity != nil {
                    revealedSecret = HiddenClipReveal.revealed(item)
                    if revealedSecret == nil { actions.secretRevealChanged?(item, false) }
                } else if !outside, revealedSecret != nil {
                    hideSecret(notify: false)
                }
            }
            .task(id: loadKey) {
                await loadThumbnailIfNeeded()
                await loadURLMetadataIfNeeded()
            }
            .task(id: fileCheckKey) {
                guard previewsAllowed, item.type == .file else { return }
                if item.isRemote || item.syncOrigin != nil {
                    missingFileCount = 0
                    return
                }
                missingFileCount = await FileClip.missing(inText: item.displayPreviewText).count
            }
            .onDisappear { focusAnchor?.unregisterProvider(for: item.id, token: menuToken) }
            .gatedDrag(
                allowed: concealment.allowsDrag && !isRenamingTitle,
                itemID: item.id,
                coordinator: dragCoordinator
            ) { origin, scale in
                closeDetailForGood()
                return buildNativeDragSession(origin: origin, scale: scale)
            }
            // One element per card: without this the icon and badge each surfaced as a duplicate button.
            // While renaming inline, expose children so VoiceOver and automation can reach the text field.
            .accessibilityElement(children: isRenamingTitle ? .contain : .ignore)
            .accessibilityIdentifier(AccessibilityID.card)
            .accessibilityLabel(label)
            .accessibilityValue(accessibilityValueText(from: value, concealed: covered || blurred))
            .voiceOverContent(
                isFocused && NSWorkspace.shared.isVoiceOverEnabled && !covered && !blurred
                    ? voiceOverContent : VoiceOverDetails()
            )
            .accessibilityHint(hidesItsContent
                ? (canRevealHidden ? "Hidden. Pastes without showing. Use Show to reveal it." : "Hidden.")
                : "Pastes this clip.")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            // The card is a plain `.onTapGesture`, not a `Button`, so nothing answers VoiceOver's own
            // default activation (Return in the rotor, double-tap) without this.
            // Pastes, hidden or not (ADR 0003); Show is its own action.
            .accessibilityAction { actions.click?(item, .activate) }
            .accessibilityAction(.showMenu) { openAccessibilityMenu() }
            .accessibilityAction(named: "Show") {
                if canRevealHidden { toggleShown() }
            }
            .accessibilityAction(named: "Copy") { actions.copy?(item) }
            .accessibilityAction(named: "Quick Look") {
                if item.sensitivity == nil, concealment.allowsQuickLook { actions.quickLook?(item) }
            }
            .accessibilityAction(named: "Delete") { actions.delete?(item) }
            .modifier(moreActions(spokenLabel: label, spokenValue: value))
            .modifier(CardEditActions(
                rename: beginRenamingTitle,
                addNote: {
                    noteText = item.userNote ?? ""
                    showNotePopover = true
                },
                addTag: {
                    tagText = ""
                    showTagPopover = true
                },
                editText: actions.editText.flatMap { edit in offersTextEdit ? { edit(item) } : nil },
                offers: offers
            ))
    }

    /// The popovers, apart from `body`: one modifier chain this long was more than Xcode 26 would type-check.
    private var popoverCard: some View {
        hoverableCard
            // Anchored here, not to the context-menu buttons: the menu closes when an item is chosen, taking a
            // popover
            // attached to it along.
                .popover(isPresented: Binding(
                    get: { decodedJWT != nil && concealment.allowsDecode },
                    set: { if !$0 { decodedJWT = nil } }
                ), arrowEdge: .top) {
                    if let decodedJWT {
                        JWTDecodePopover(result: decodedJWT) { copyDecodedPayload($0) }
                            .onAppear {
                                actions.decodePopoverKeys?(DecodePopoverKeys(
                                    close: { self.decodedJWT = nil },
                                    copy: { copyDecodedPayload() }
                                ))
                            }
                            .onDisappear { actions.decodePopoverKeys?(nil) }
                            .onExitCommand { self.decodedJWT = nil }
                    }
                }
                .popover(isPresented: $showNotePopover, arrowEdge: .top) {
                    NotePopover(
                        noteText: $noteText,
                        onRemove: item.userNote == nil ? nil : {
                            edit { $0.userNote = nil }
                            showNotePopover = false
                        }
                    ) {
                        let trimmed = noteText.trimmingCharacters(in: .whitespaces)
                        edit { $0.userNote = trimmed.isEmpty ? nil : trimmed }
                        showNotePopover = false
                    }
                }
                .popover(isPresented: $showTagPopover, arrowEdge: .top) {
                    TagPopover(tagText: $tagText) {
                        let trimmed = tagText.trimmingCharacters(in: .whitespaces)
                        if !trimmed.isEmpty, !item.tags.contains(trimmed) {
                            edit { clip in
                                var updated = clip.tags
                                updated.append(trimmed)
                                clip.tags = updated
                            }
                        }
                        showTagPopover = false
                    }
                }
    }

    /// Hover and keyboard focus both drive the detail popover.
    private var hoverableCard: some View {
        let itemID = item.id
        return decoratedCard
            .contentShape(Rectangle())
            .onHover { hovering in
                let effective = rawHover.update(rawHovered: hovering, pointerMoved: hoverArmed)
                if isHovered != effective { isHovered = effective }
            }
            // Keyboard focus reveals the detail too, but only once the user has
            // navigated with the keyboard (`revealsDetail`); an idle shelf must not show it. Hover,
            // the reveal flag and the suppression flag are watched separately so each change
            // restarts the dwell.
            .onChange(of: isHovered) { _, hovering in
                if hovering {
                    actions.pointerEntered?()
                    graceTask?.cancel()
                    detailHeld = false
                } else {
                    detailSpent = false
                    if showDetailPopover,
                       DetailPopoverPolicy.waitsForPointer(contentScrolls: detailScrolls || detailCopiesText)
                    {
                        startDetailGrace()
                    }
                }
                restartDetailPopoverTimer()
            }
            .onChange(of: detailHeld) { _, _ in restartDetailPopoverTimer() }
            .onChange(of: showDetailPopover) { _, showing in
                guard !showing else { return }
                graceTask?.cancel()
                detailHeld = false
                pointerInDetail = false
                detailScrolls = false
                detailCopiesText = false
            }
            .onChange(of: hoverArmed) { _, armed in
                let effective = rawHover.update(pointerMoved: armed)
                if isHovered != effective { isHovered = effective }
                restartDetailPopoverTimer()
            }
            .onChange(of: scrollState?.menuOpenings) { _, _ in
                // Its own context menu must not open under the popover.
                guard isHovered || rawHover.isInside || showDetailPopover else { return }
                closeDetailForGood()
            }
            .onChange(of: revealsDetail) { _, _ in restartDetailPopoverTimer() }
            .onChange(of: detailSuppressed) { _, _ in restartDetailPopoverTimer() }
            .onChange(of: concealment.isConcealed) { _, isConcealed in
                if isConcealed { showNotePopover = false }
                restartDetailPopoverTimer()
            }
            .onChange(of: isScrolling) { _, _ in restartDetailPopoverTimer() }
            .hoverCard(
                target: .init(id: itemID, modelID: item.persistentModelID, container: modelContext.container),
                isPresented: $showDetailPopover, takesPointer: detailScrolls || detailCopiesText,
                callbacks: .init(onPointerInside: { pointerInsideDetail($0) }, onEscape: { closeDetailForGood() }),
                content: { detailCard(id: itemID) }
            )
    }

    /// Split out of `body` (SwiftUI type-checker perf: this file's modifier chain is long enough
    /// that adding one more to a single expression made it time out).
    private var decoratedCard: some View {
        let current = specimen
        return standardCard(current)
            .frame(width: cardDimensions.width, height: cardDimensions.height)
            .clipShape(RoundedRectangle(cornerRadius: Self.cardCornerRadius))
            // Under the covers, which draw the mark themselves (ADR 0015), and under the focus ring.
            .overlay(alignment: .topLeading) { markTab }
            .overlay {
                if item.analysisPending, item.type != .image {
                    analysisPendingOverlay
                } else if isBlurredAsSensitive {
                    CoveredCardFace(
                        facts: coverFacts,
                        cornerRadius: Self.cardCornerRadius,
                        ringColor: isFocused || isSelected || isSuggested ? accent : nil,
                        note: String(localized: "Sensitive content"),
                        title: personTitle,
                        show: performShow
                    )
                }
            }
            .modifier(GlassCardModifier(
                isSelected: isSelected,
                isFocused: isFocused,
                isHovered: isPointed,
                isLifted: isLifted,
                isSuggested: isSuggested,
                cornerRadius: Self.cardCornerRadius,
                glowColorHex: footGlowColorHex, showsGlow: showsFootGlow(for: current), markTint: markTint
            ))
            .overlay {
                if item.sensitivity != nil, revealedSecret != nil, !isCoveredForPrivacy, !isBlurredAsSensitive {
                    RoundedRectangle(cornerRadius: Self.cardCornerRadius - 1, style: .continuous)
                        .strokeBorder(Color.statusWarning.opacity(0.45), lineWidth: 1.25)
                        .padding(1)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white, accent)
                        .padding(7)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .overlay {
                if isCoveredForPrivacy {
                    // A neutral flat ground under the material: over the card's own tint the cover showed an image's or
                    // a color's dominant color (D-02).
                    CoveredCardFace(
                        facts: coverFacts,
                        cornerRadius: Self.cardCornerRadius,
                        ringColor: isFocused || isSelected || isSuggested ? accent : nil,
                        show: performShow
                    )
                }
            }
            .offset(y: isLifted ? -6 : 0)
            .animation(Motion.animation(.pestoMove), value: isLifted)
            .animation(Motion.animation(.pestoQuick), value: isFocused)
            .animation(Motion.animation(.pestoQuick), value: isSelected)
            .animation(Motion.animation(.pestoPop), value: isSuggested)
    }

    /// Built from gridPreview so a masked secret is never read out or exposed to automation.
    var playsAnimations: Bool {
        !isScrolling
            && AnimatedImagePlayback.shouldAnimate(autoPlayAllowed: autoPlayAllowed, isActive: isPointed || isFocused)
    }

    func reveal() {
        isNSFWRevealed = true
        actions.revealChanged?(item, true)
    }

    /// ⌘Return: Show a covered clip, or Hide it again. A clip that is not hidden does nothing.
    func showShortcut() {
        if isPrivacyBlurred {
            if isCoveredForPrivacy { reveal() } else { hideAgain() }
        } else if isBlurredAsSensitive {
            reveal()
        } else if item.isCoveredByContentFilter(in: nsfwMode) {
            hideAgain()
        } else if item.sensitivity != nil, canRevealHidden {
            toggleReveal()
        }
    }

    /// An edit to this clip from one of its own popovers or menus: through the shelf's editor when there is one, so the
    /// save can roll back, the person hears of a failure and the search row follows; on its own otherwise.
    /// Built apart from `decoratedCard`: its closures and ternary were more than the compiler would type-check there.
    private func moreActions(spokenLabel: String, spokenValue: String) -> CardMoreActions {
        let link: LinkOpenPolicy.Action = item.type == .url ? LinkOpenPolicy
            .action(for: item.displayPreviewText) : .none
        let pin: (() -> Void)? = actions.togglePin.map { toggle in { toggle(item) } }
        return CardMoreActions(
            isPinned: item.isPinned,
            togglePin: pin,
            openLink: link,
            tags: item.tags,
            removeTag: removeTagFromItem,
            copyRecognizedText: recognizedTextAction,
            isFocused: isFocused,
            spokenCard: "\(spokenLabel), \(spokenValue)",
            offers: offers
        )
    }

    private func removeTagFromItem(_ tag: String) {
        edit { $0.tags.removeAll { $0 == tag } }
    }

    func edit(_ change: (ClipboardItem) -> Void) {
        if let clipEditor {
            clipEditor.edit(item, change)
        } else {
            change(item)
            do {
                try modelContext.saveOrRollback()
            } catch {
                cardLoadingLogger.error("An edit was not saved: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func hideAgain() {
        isNSFWRevealed = false
        actions.revealChanged?(item, false)
    }

    var coverFacts: CoverFacts {
        CoverFacts(item: item, number: shortcutNumber, inCollection: showsFirstCopyTime)
    }

    private func accessibilityValueText(from baseValue: String, concealed: Bool) -> String {
        if concealed { return baseValue }
        var value = switch revealedSecret {
        case let .text(shown): "\(baseValue), shown: \(shown)"
        case .picture: "\(baseValue), picture shown"
        case nil: baseValue
        }
        if isSuggested {
            value += ", suggested"
        }
        return value
    }

    // MARK: - Card layouts

    @ViewBuilder
    private func standardCard(_ current: CardSpecimen) -> some View {
        switch current {
        case let .fullBleedPicture(fit, isAnimated): fullBleedPictureCard(fit: fit, isAnimated: isAnimated)
        case let .fullBleedColor(ink, fill): fullBleedColorCard(ink: ink, fill: fill)
        case .standard where item.type == .url && urlOGImage != nil
            && !concealment.isConcealed && !hidesItsContent:
            fullBleedLinkCard
        default: classicCard(current)
        }
    }

    private func classicCard(_ current: CardSpecimen) -> some View {
        let topTitle = hasTopTitleSlot(for: current)
        return VStack(alignment: .leading, spacing: 0) {
            if hasFullWidthBody(for: current) {
                VStack(alignment: .leading, spacing: 3) {
                    if topTitle {
                        classicTitleSlot
                            .padding(.horizontal, 4)
                            .padding(.top, CardLayout.contentTopInset - 4)
                    }
                    cardContent(current)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            } else {
                // Text starts at the top, as in a note; centring it left short clips floating in the middle.
                VStack(alignment: .leading, spacing: 3) {
                    if topTitle { classicTitleSlot }
                    cardContent(current)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.leading, 10)
                .padding(.trailing, isSelected ? 28 : 10)
                .padding(.top, CardLayout.contentTopInset)
                Spacer(minLength: 4)
            }

            let suppressesCodeLang: Bool = if case let .code(codeSpec) = current {
                codeSpec.formatBadge != nil
            } else {
                false
            }
            metaLine(MetaLineStyle(wholeClip: current.showsWholeClip, suppressesCodeLanguage: suppressesCodeLang))
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
        }
    }

    /// Pictures, colors, and OG link cards fill the card visually (without glyphs, which keep their text mark wash).
    var hasVisualFullBleed: Bool {
        (item.type == .image && item.sensitivity == nil) || item.type == .color
            || (item.type == .url && urlOGImage != nil)
            || (item.isSVGSource && shownThumbnail != nil)
    }

    private func hasFullWidthBody(for current: CardSpecimen) -> Bool {
        if case .glyph = current { return true }
        return hasVisualFullBleed || isGlyphCard
    }
}
