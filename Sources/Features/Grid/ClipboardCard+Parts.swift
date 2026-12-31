// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

@MainActor
extension ClipboardCard {
    @ViewBuilder
    var selectionIndicator: some View {
        if isSelected {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white, accent)
                .padding(7)
                .allowsHitTesting(false)
                .transition(.scale.combined(with: .opacity))
        } else if hasSelection {
            Image(systemName: "circle")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(isPointed || isFocused ? accent : Color.secondary.opacity(0.65))
                .background(Circle().fill(Color.opaqueSurface.opacity(0.75)).padding(2))
                .padding(7)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    @ViewBuilder
    var stateBadges: some View {
        if let expiry = item.expiresAt {
            let isBurnAfterPaste = expiry == .distantPast
            Image(systemName: isBurnAfterPaste ? "flame.fill" : "clock.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isBurnAfterPaste ? Color.orange : Color.secondary)
        }
        if item.isPinned, item.isTemplate {
            Image(systemName: "curlybraces")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(accent.opacity(0.9))
        }
    }

    /// The person's title when this card may show it: a cover shows it, except the screen-share cover and Hide Clip
    /// Contents (ADR 0015).
    var personTitle: String? {
        CardTitles.person(item.customTitle, concealment: concealment)
    }

    /// The title drawn as a label; none while the rename field is open in its place.
    var trimmedCustomTitle: String? {
        isRenamingTitle ? nil : personTitle
    }

    var trimmedOgTitle: String? {
        guard item.type == .url else { return nil }
        return CardTitles.link(custom: nil, og: item.ogTitle, concealed: concealment.isConcealed).pageTitle
    }

    /// A link's own page title. The person's title is a kicker above it and never replaces it (ADR 0015).
    var faceLinkTitle: String? {
        trimmedOgTitle
    }

    var showsTitleOnCardFace: Bool {
        personTitle != nil
    }

    func showsTopTitleKicker(for current: CardSpecimen) -> Bool {
        guard showsTitleOnCardFace else { return false }
        if item.type == .url, urlOGImage != nil { return false }
        switch current {
        case .fullBleedPicture, .fullBleedColor: return false
        default: return true
        }
    }

    func hasTopTitleSlot(for current: CardSpecimen) -> Bool {
        showsTopTitleKicker(for: current) || isRenamingTitle
    }

    var showsTopTitleKicker: Bool {
        guard showsTitleOnCardFace else { return false }
        if item.type == .url, urlOGImage != nil { return false }
        if item.type == .image, shownThumbnail != nil, item.sensitivityRaw == nil { return false }
        if item.type == .color, item.sensitivityRaw == nil { return false }
        return true
    }

    var hasTopTitleSlot: Bool {
        showsTopTitleKicker || isRenamingTitle
    }

    @ViewBuilder
    var classicTitleSlot: some View {
        if isRenamingTitle {
            renameOverlay
        } else if showsTopTitleKicker, let title = trimmedCustomTitle {
            titleKicker(title)
        }
    }

    var usesRichURLBody: Bool {
        item.type == .url && (trimmedOgTitle != nil || item.ogSiteName != nil || urlFavicon != nil)
    }

    func beginRenamingTitle() {
        renameText = item.customTitle ?? ""
        isRenamingTitle = true
        renameFieldFocused = true
    }

    func renameableTitleChip<Content: View>(@ViewBuilder content: @escaping () -> Content) -> some View {
        RenameableTitle(isActive: isFocused && offers(.rename), rename: beginRenamingTitle, content: content)
    }

    func titleKicker(_ title: String) -> some View {
        renameableTitleChip {
            Text(title)
                .scaledFont(size: bodySize(12), weight: .semibold, maxScale: 1.2)
                .foregroundStyle(.primary.opacity(0.95))
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    @ViewBuilder
    var cardBody: some View {
        if item.sensitivity != nil {
            sensitiveBody
        } else if usesRichURLBody {
            urlRichBody
        } else if item.type == .file {
            FileCardBody(
                text: item.displayPreviewText,
                animates: playsAnimations,
                isRemote: item.isRemote || item.syncOrigin != nil,
                cardDimensions: cardDimensions,
                onMissingCountChanged: { count in
                    if missingFileCount != count { missingFileCount = count }
                }
            )
        } else if !item.gridPreview.contains(where: { !$0.isWhitespace }) {
            emptyBodyPlaceholder
        } else if item.isTemplate {
            SnippetSpecimenBody(rawText: item.gridPreview, cardDimensions: cardDimensions, hasTitle: hasTopTitleSlot)
        } else {
            paragraphBody
        }
    }

    /// How many lines of text fit between the header and the footer at the chosen card size.
    var textLineLimit: Int {
        CardLayout.textLineLimit(for: cardDimensions, hasTitle: hasTopTitleSlot)
    }

    /// Body text follows the card-size setting (`CardTextScale`): larger cards draw larger text.
    func bodySize(_ base: CGFloat) -> CGFloat {
        CardTextScale.size(base, cardWidth: cardDimensions.width)
    }

    func commitTitleRename() {
        guard isRenamingTitle else { return }
        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        edit { $0.customTitle = trimmed.isEmpty ? nil : trimmed }
        isRenamingTitle = false
    }

    /// The field takes the place of the resting title and has the same line height: a hidden title line reserves it and
    /// the field is laid over it, so the Remove button's taller hit target moves nothing (ADR 0015).
    var renameOverlay: some View {
        Text(" ")
            .scaledFont(size: bodySize(12), weight: .semibold, maxScale: 1.2)
            .lineLimit(1)
            .hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) { renameField }
    }

    private var renameField: some View {
        HStack(spacing: 6) {
            TextField("Title", text: $renameText)
                .focused($renameFieldFocused)
                // The context menu that started the rename is still closing, and hands the keyboard back to the shelf
                // when it has gone, so the field asks for it a moment later.
                .task {
                    try? await Task.sleep(for: .milliseconds(200))
                    renameFieldFocused = true
                }
                // Text size capped: fills a fixed-size card.
                .scaledFont(size: bodySize(12), weight: .semibold, maxScale: 1.2)
                .textFieldStyle(.plain)
                .onSubmit(commitTitleRename)
                .onChange(of: renameFieldFocused) { wasFocused, nowFocused in
                    if wasFocused, !nowFocused {
                        commitTitleRename()
                    }
                }
                .onChange(of: isFocused) { wasFocused, nowFocused in
                    if wasFocused, !nowFocused {
                        commitTitleRename()
                    }
                }
                .onExitCommand {
                    isRenamingTitle = false
                }
            if !renameText.isEmpty || item.customTitle != nil {
                Button {
                    isRenamingTitle = false
                    edit { $0.customTitle = nil }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .pestoQuiet()
                        .pestoHitTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove Title")
                .help("Remove Title")
            }
        }
    }

    /// Top to bottom: favicon and host, the page title, then the path. Under the person's kicker (drawn by
    /// `classicTitleSlot`) the page title has two lines and without one three; when space runs out the path goes first,
    /// then the page title's second line. The host never goes (ADR 0015).
    var urlRichBody: some View {
        let hasKicker = hasTopTitleSlot
        let budget = CardLayout.textHeightBudget(for: cardDimensions, hasTitle: hasKicker)
        let fullLines = hasKicker ? 2 : 3
        let hasPath = !(LinkDisplay.parse(item.displayPreviewText)?.rest.isEmpty ?? true)
        var variants = [
            RichLinkVariant(pageLines: fullLines, showsPath: false),
            RichLinkVariant(pageLines: 1, showsPath: false)
        ]
        if hasPath { variants.insert(RichLinkVariant(pageLines: fullLines, showsPath: true), at: 0) }
        return ViewThatFits(in: .vertical) {
            ForEach(variants, id: \.self) { richLinkRows($0) }
        }
        .frame(maxHeight: budget, alignment: .topLeading)
    }

    struct RichLinkVariant: Hashable {
        let pageLines: Int
        let showsPath: Bool
    }

    private func richLinkRows(_ variant: RichLinkVariant) -> some View {
        let parsedLink = LinkDisplay.parse(item.displayPreviewText)
        let fallbackSymbol = parsedLink.map { CardSpecimen.linkShape(host: $0.host, path: $0.rest).symbolName }
            ?? "globe"
        let cleanBreadcrumb = parsedLink.flatMap { link -> String? in
            let parts = link.rest.split(separator: "/").filter { !$0.isEmpty }
            return parts.isEmpty ? nil : parts.prefix(3).joined(separator: " \u{203A} ")
        }
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .center, spacing: 5) {
                if let favicon = urlFavicon {
                    Image(nsImage: favicon)
                        .resizable()
                        .frame(width: 14, height: 14)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                } else {
                    Image(systemName: fallbackSymbol)
                        .font(.system(size: 11))
                        .foregroundStyle(accent.opacity(0.85))
                }
                Text(LinkDisplay.siteName(item.ogSiteName, of: item.displayPreviewText) ?? "")
                    .scaledFont(size: 10.5, weight: .medium, maxScale: 1.25)
                    .pestoQuiet()
                    .lineLimit(1)
            }
            if let title = faceLinkTitle {
                Text(title)
                    .scaledFont(size: bodySize(14), weight: .semibold, maxScale: 1.25)
                    .lineLimit(variant.pageLines)
                    .foregroundStyle(.primary.opacity(0.92))
            }
            if variant.showsPath, let breadcrumb = cleanBreadcrumb ?? parsedLink?.rest {
                Text(breadcrumb)
                    .scaledFont(size: bodySize(11), maxScale: 1.0)
                    .pestoQuiet()
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    var sensitiveBody: some View {
        if item.type == .image {
            secretPictureBody
        } else {
            secretTextBody
        }
    }

    private var secretTextBody: some View {
        let rawMask = item.localizedMaskedPreview ?? item.sensitivityMaskedPreview ?? "Secret"
        let display = SecretMaskFormatter.parse(category: item.sensitivity, maskedPreview: rawMask)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .center, spacing: 5) {
                lockGlyph
                Text(display.eyebrowLabel)
                    .scaledFont(size: 10, weight: .semibold, maxScale: 1.15)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                revealButton
            }
            if case let .text(revealed)? = revealedSecret {
                Text(revealed)
                    .scaledFont(size: bodySize(12.5), design: .monospaced, maxScale: 1.25)
                    .lineLimit(textLineLimit)
                    .foregroundStyle(.primary)
            } else {
                SecretMaskSpecimenBody(display: display, maskSize: bodySize(13))
            }
        }
    }

    /// A picture that holds a secret wears the same cover as a text: a lock, the mask and a label that says it is a
    /// picture. Show draws the picture in place under it (ADR 0003).
    private var secretPictureBody: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 5) {
                lockGlyph.padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Label("Picture", systemImage: "photo")
                        .scaledFont(size: 10, weight: .medium, maxScale: 1.3)
                        .pestoQuiet()
                    if revealedSecret == nil {
                        Text(item.localizedMaskedPreview ?? item.sensitivityMaskedPreview ?? "Secret")
                            .scaledFont(size: bodySize(13), maxScale: 1.3)
                            .lineLimit(2)
                            .pestoQuiet()
                    }
                }
                Spacer(minLength: 0)
                revealButton
            }
            if revealedSecret == .picture {
                shownSecretPicture
            }
        }
    }

    private var shownSecretPicture: some View {
        Color.clear
            .overlay {
                if let shown = shownThumbnail {
                    if shown.isAnimated {
                        AnimatedImageView(image: shown.image, animates: playsAnimations)
                    } else {
                        Image(nsImage: shown.image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    }
                } else {
                    Image(systemName: "photo")
                        .font(.title2)
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier(AccessibilityID.shownSecretPicture)
    }

    private var lockGlyph: some View {
        let hiddenSymbol = SecretMaskFormatter.symbolName(for: item.sensitivity)
        return Image(systemName: revealedSecret == nil ? hiddenSymbol : "lock.open.fill")
            .font(.system(size: 10))
            .foregroundStyle(Color.statusWarning)
    }

    @ViewBuilder
    private var revealButton: some View {
        if canRevealHidden {
            Button {
                toggleShown()
            } label: {
                Image(systemName: revealedSecret == nil ? "eye" : "eye.slash")
                    .font(.system(size: 11))
                    .pestoQuiet()
                    .pestoHitTarget()
            }
            .buttonStyle(.plain)
            .help(revealedSecret == nil ? "Show" : "Hide")
            .accessibilityLabel(revealedSecret == nil ? "Show" : "Hide")
            .accessibilityIdentifier(AccessibilityID.revealHiddenClip)
        }
    }

    /// Shows a masked clip's real text until Hide, after Touch ID or the account password; it also hides when the card
    /// leaves the screen, the shelf closes, the history locks or the contents are covered (ADR 0003). Quick Look asks
    /// the same, so neither is a way round the other.
    func toggleReveal() {
        guard revealedSecret == nil else {
            hideSecret()
            return
        }
        Task {
            guard let revealed = await CardReveal.reveal(item, authenticate: actions.authenticate) else { return }
            revealedSecret = revealed
            actions.secretRevealChanged?(item, true)
        }
    }

    func hideSecret(notify: Bool = true) {
        let wasShown = revealedSecret != nil
        revealedSecret = nil
        if case .jwt = activePopover { activePopover = nil }
        if thumbnail != nil, item.type == .image, item.sensitivity != nil {
            releaseOffscreenThumbnail()
        }
        if notify, wasShown {
            actions.secretRevealChanged?(item, false)
        }
    }

    func releaseOffscreenThumbnail() {
        thumbnail = nil
        thumbnailBackdrop = nil
        thumbnailIsAnimated = false
        thumbnailByteSize = 0
        urlOGImage = nil
        urlOGImageIsAnimated = false
        urlFavicon = nil
    }

    /// Copy Payload, from the button or Return: the payload goes out concealed and the popover closes.
    func copyDecodedPayload(_ text: String? = nil) {
        guard case let .jwt(.decoded(decoding))? = activePopover else { return }
        actions.copyProtectedText?(text ?? decoding.payloadJSON)
        activePopover = nil
    }

    /// Decode JWT: the same authentication as Show, and the popover goes where Show goes (ADR 0003).
    func decodeJWT() {
        guard let decode = actions.decodeJWT else { return }
        let startGeneration = hideSecretsGeneration
        let startHash = item.contentHash
        Task {
            guard let result = await decode(item),
                  hideSecretsGeneration == startGeneration,
                  previewsAllowed,
                  concealment.allowsDecode,
                  item.sensitivity == .jwt,
                  item.contentHash == startHash else { return }
            activePopover = .jwt(result)
        }
    }

    func footerDetail(withLines: Bool) -> String? {
        switch item.type {
        case .text, .code: characterCountText(withLines: withLines)
        case .color: item.gridPreview
        case .image:
            if let width = item.pixelWidth, let height = item.pixelHeight, width > 0, height > 0 {
                "\(width) × \(height)"
            } else {
                ByteCountFormatter.string(fromByteCount: Int64(item.byteSize), countStyle: .file)
            }
        default: nil
        }
    }

    func shortcutKeycap(_ number: Int) -> some View {
        Keycap(symbol: "\u{2318}\(number)", size: .compact)
            .accessibilityHidden(true)
    }

    /// `onDark` is a row over a picture or color, where a chip's usual tint would not read: white text on a dark chip.
    func tagChipsRow(onDark: Bool = false) -> some View {
        let over = pictureOverlay
        // A clipped row, not a nested ScrollView: a horizontal scroll view inside the shelf's own one took trackpad
        // scrolls that began over a tag, so the shelf stuck.
        return HStack(spacing: 3) {
            ForEach(item.tags, id: \.self) { tag in
                Button {
                    suppressNextSingleClick = true
                    PopUpMenuButton<EmptyView>.presentAtPointer(items: [.action(String(localized: "Remove Tag")) {
                        guard mayFetchPreview() else { return }
                        edit { clip in
                            var updated = clip.tags
                            updated.removeAll { $0 == tag }
                            clip.tags = updated
                        }
                    }])
                } label: {
                    HStack(spacing: 4) {
                        Circle().fill(TagColor.color(for: tag)).frame(width: 6, height: 6)
                        Text(tag)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(onDark ? over.ink : Color.primary)
                    }
                    .padding(.horizontal, 6)
                    .frame(minHeight: 20)
                    .background(
                        onDark ? surface.opacity(PictureScrim.pillOpacity) : TagColor.color(for: tag).opacity(0.18),
                        in: Capsule()
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tag \(tag)")
                .accessibilityHint("Opens tag actions")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
    }

    var detectedColor: Color? {
        guard item.type == .color else { return nil }
        return ColorStringDetector.detectWholeColor(in: item.gridPreview)
    }

    func sensitivityBadge(_ category: SensitivityCategory) -> some View {
        HStack(spacing: 3) {
            Image(systemName: "lock.fill")
                .font(.caption2)
                .foregroundStyle(Color.statusWarning)
            Text(category.badgeLabel)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.primary.opacity(0.85))
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2.5)
        .background(Color.orange.opacity(0.22), in: Capsule())
    }

    func characterCountText(withLines: Bool) -> String? {
        guard item.type == .text || item.type == .code, item.sensitivity == nil else { return nil }
        let previewLimit = CardPreviewText.previewLength
        let known = item.textLength
        let preview = item.displayPreviewText
        let count = known > 0 ? known : preview.count
        guard count > 0 else { return nil }
        if known == 0, count >= previewLimit { return "\(previewLimit)+ characters" }
        let characters = String(localized: "\(count) characters")
        guard withLines, let lines = CardPreviewText.footerLineCount(of: preview, textLength: known) else {
            return characters
        }
        return characters + " \u{00B7} " + String(localized: "\(lines) lines")
    }

    var timeAgo: String {
        CardAge.text(for: item, inCollection: showsFirstCopyTime)
    }

    struct BadgeMeta {
        let label: String
        let symbol: String
        let color: Color
    }

    var typeMeta: BadgeMeta {
        let presentation = item.type.presentation
        let label = item.type == .code ? (item.detectedLanguage.map(\.capitalized) ?? presentation.label) : presentation
            .label
        return BadgeMeta(label: label, symbol: presentation.symbolName, color: typeColor)
    }

    var typeColor: Color {
        switch item.type {
        case .text: .secondary
        case .url: .blue
        case .image: .orange
        case .file: Color(red: 0.65, green: 0.42, blue: 0.18)
        case .color: .purple
        case .code: .green
        }
    }

    func collectionBadge(_ collection: CollectionRef, showsName: Bool = true) -> some View {
        HStack(spacing: 3) {
            CollectionIcon(symbolName: collection.symbolName)
                .font(.caption2.weight(.medium))
            if showsName {
                Text(collection.name)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .foregroundStyle(AdaptiveContrast.quiet(contrast))
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        // A material, not glass: cards are content and Liquid Glass is chrome, and a `.glassEffect` on every card in a
        // collection cost about 8 ms of a 60 ms collection switch over a long history (docs/perf/shelf-2026-11.md). Not
        // GlassChipModifier: that fallback renders `.clear` at rest, and this badge sits directly on arbitrary card
        // content and imagery, so it stays visibly frosted.
        .adaptiveMaterialBackground(in: Capsule())
    }
}
