// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// How the line of facts is drawn on one kind of card. `over` is set on a picture or a color, where the card's own
/// text colors would not read: on a picture everything sits on the pill ground (ADR 0015's contrast rule), on a color
/// it is the fill's own ink.
struct MetaLineStyle {
    var over: CardInkOverlay?
    var onPicture = false
    var showsGIF = false
    var wholeClip = false

    var withoutGIFLabel: MetaLineStyle {
        var style = self
        style.showsGIF = false
        return style
    }
}

@MainActor
extension ClipboardCard {
    /// `showsFirstCopyTime` is set on a collection's own shelf, where every card would carry the same collection badge.
    private var isOnCollectionsOwnShelf: Bool {
        showsFirstCopyTime
    }

    var metaFacts: CardMetaLine.Facts {
        CardMetaLine.Facts(
            title: personTitle,
            source: item.isRemote ? String(localized: "Another device") : item.knownSourceAppName,
            age: timeAgo,
            measure: [footerDetail(withLines: true), footerDetail(withLines: false)].compactMap(\.self),
            isActive: isFocused || isPointed,
            showsTitleOnFace: showsTitleOnCardFace,
            measureOutlastsSource: item.type == .image
        )
    }

    private var codeLanguageLabel: String? {
        guard item.type == .code, item.sensitivityRaw == nil, !item.analysisPending,
              let raw = detectedLanguage ?? item.detectedLanguage, !raw.isEmpty else { return nil }
        if raw.lowercased() == "json",
           CardSpecimen.codeSpecimen(for: item.gridPreview, language: raw).formatBadge != nil
        {
            return nil
        }
        return CardSpecimenPalette.languageLabel(raw)
    }

    /// The one line of facts at the foot of every card (ADR 0015): the shortcut number, where the clip came from, its
    /// age (and its size on the card being looked at), then what the person did to it (expiry, snippet, shortcut, pin,
    /// collection).
    func metaLine(_ style: MetaLineStyle) -> some View {
        var facts = metaFacts
        facts.showsWholeClip = style.wholeClip
        // A picture's dimensions join its line on the focused card (ADR 0015); a color's measure is its own label.
        if style.over != nil, item.type != .image { facts.measure = [] }
        #if DEBUG
        let nameOnlyFixture = SourceIconCache.shared.isNameOnlyFixture(forBundleID: item.sourceBundleID)
        #else
        let nameOnlyFixture = false
        #endif
        var texts = CardMetaLine.candidates(facts, preferSourceWhenCompact: nameOnlyFixture)
        if let lang = codeLanguageLabel {
            var withLangFacts = facts
            withLangFacts.source = facts.source.map { "\($0) \u{00B7} \(lang)" } ?? lang
            let langCandidates = CardMetaLine.candidates(withLangFacts, preferSourceWhenCompact: nameOnlyFixture)
                .filter { $0.contains(lang) }
            var merged: [String] = []
            for candidate in langCandidates + texts where !merged.contains(candidate) {
                merged.append(candidate)
            }
            texts = merged
        }
        return VStack(alignment: .leading, spacing: 4) {
            if !item.tags.isEmpty {
                tagChipsRow(onDark: style.onPicture)
            }
            ViewThatFits(in: .horizontal) {
                ForEach(texts, id: \.self) { text in
                    metaRow(text: text, namesCollection: true, style: style)
                }
                metaRow(text: texts.last, namesCollection: false, style: style)
                // A GIF says what it is by moving; the age is worth more than its label on a narrow card.
                metaRow(text: texts.last, namesCollection: false, style: style.withoutGIFLabel)
                // The tab still says the color; a shape (Differentiate Without Color) never gives way (ADR 0015).
                if markDisplay?.givesWayWhenNarrow == true {
                    metaRow(text: texts.last, namesCollection: false, style: style.withoutGIFLabel, showsMark: false)
                }
                metaRow(text: nil, namesCollection: false, style: style, showsMark: markDisplay?.usesShape == true)
            }
        }
        .environment(\.colorScheme, style.over?.scheme ?? colorScheme)
    }

    private func metaRow(
        text: String?, namesCollection: Bool, style: MetaLineStyle, showsMark: Bool = true
    )
    -> some View {
        HStack(alignment: .center, spacing: 6) {
            if let number = shortcutNumber {
                let restingOpacity = (isFocused || isPointed || contrast == .increased) ? 1.0 : 0.72
                if let over = style.over {
                    ContentFirstPill(text: "\u{2318}\(number)", ink: over.ink, onPicture: style.onPicture)
                        .opacity(restingOpacity)
                } else {
                    shortcutKeycap(number)
                        .opacity(restingOpacity)
                }
            }
            sourceLabel(text: text, style: style)
            Spacer(minLength: 4)
            if showsMark, markStyle.showsDot, let markDisplay {
                CardMarkDot(display: markDisplay, ring: markRing(style))
                    .metaGround(style, surface: surface)
            }
            if style.showsGIF, let over = style.over {
                ContentFirstPill(text: "GIF", ink: over.ink, onPicture: style.onPicture)
                    .opacity(playsAnimations ? 0 : 1)
                    .animation(Motion.animation(.pestoQuick), value: playsAnimations)
            }
            if hasStateMarks {
                stateMarks.metaGround(style, surface: surface)
            }
            if !isOnCollectionsOwnShelf, let collectionID = item.collectionID,
               let collection = availableCollections.first(where: { $0.id == collectionID })
            {
                if let over = style.over {
                    contentFirstCollectionBadge(
                        collection, ink: over.ink, onPicture: style.onPicture, showsName: namesCollection
                    )
                } else {
                    collectionBadge(collection, showsName: namesCollection)
                }
            }
            if style.over == nil, item.type == .image, let category = item.sensitivity {
                sensitivityBadge(category)
            }
        }
    }

    private func sourceLabel(text: String?, style: MetaLineStyle) -> some View {
        HStack(alignment: .center, spacing: 5) {
            sourceTile
            if let text {
                Text(text)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(style.over
                        .map { AnyShapeStyle($0.ink) } ?? AnyShapeStyle(AdaptiveContrast.quiet(contrast)))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .metaGround(style, surface: surface)
    }

    @ViewBuilder
    private var sourceTile: some View {
        if let customSymbol = item.customSymbolName {
            CollectionIcon(symbolName: customSymbol)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: CardLayout.sourceTileSize, height: CardLayout.sourceTileSize)
                .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        } else if item.isRemote {
            RemoteSourceTile()
        } else {
            SourceAppIconView(
                bundleID: item.sourceBundleID,
                appName: item.sourceAppName,
                size: CardLayout.sourceTileSize
            )
        }
    }

    private var showsPin: Bool {
        CardMetaLine.showsPin(
            isPinned: item.isPinned, isSnippet: item.isTemplate, hasShortcut: item.pinnedHotkeyIndex != nil
        )
    }

    /// The ground a mark's dot is ringed in: the card's own, or on a color the fill's ink.
    private func markRing(_ style: MetaLineStyle) -> Color {
        guard let over = style.over, !style.onPicture else {
            guard let markDisplay, markStyle.showsTint else { return surface }
            let dark = colorScheme == .dark
            return surface.mix(with: markDisplay.fill(dark: dark), by: MarkStyle.tintAlpha(dark: dark))
        }
        return over.ink
    }

    private var hasStateMarks: Bool {
        item.expiresAt != nil || item.isPinned || item.pinnedHotkeyIndex != nil
    }

    private var stateMarks: some View {
        HStack(alignment: .center, spacing: 5) {
            stateBadges
            if let slot = item.pinnedHotkeyIndex {
                Keycap(symbol: "\u{2303}\(slot)", size: .compact).accessibilityHidden(true)
            }
            if showsPin {
                Image(systemName: "pin.fill")
                    .font(.caption2)
                    .foregroundStyle(.tint)
                    .symbolEffect(.bounce, options: .nonRepeating, value: Motion.reduceMotion ? false : item.isPinned)
            }
        }
    }

    /// The collection badge without the frosted ground the standard card gives it, which no contrast can be promised
    /// for over a picture: the pill ground there, the fill's own ink on a color.
    private func contentFirstCollectionBadge(
        _ collection: CollectionRef, ink: Color, onPicture: Bool, showsName: Bool
    )
    -> some View {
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
        .foregroundStyle(ink.opacity(PictureScrim.badgeOpacity))
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background {
            if onPicture { Capsule().fill(surface.opacity(PictureScrim.pillOpacity)) }
        }
    }
}

private extension View {
    /// On a picture nothing is drawn without the pill ground, which is what keeps 4.5:1 over the brightest one
    /// (`PictureScrimTests`); anywhere else the content stands on the card.
    @ViewBuilder
    func metaGround(_ style: MetaLineStyle, surface: Color) -> some View {
        if style.onPicture {
            padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(
                    surface.opacity(PictureScrim.pillOpacity), in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.32), lineWidth: 1)
                }
        } else {
            self
        }
    }
}
