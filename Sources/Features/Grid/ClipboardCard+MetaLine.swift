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
    var suppressesCodeLanguage = false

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

    private func codeLanguageLabel(suppressed: Bool) -> String? {
        guard !suppressed, item.type == .code, item.sensitivityRaw == nil, !item.analysisPending,
              let raw = detectedLanguage ?? item.detectedLanguage, !raw.isEmpty else { return nil }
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
        if let lang = codeLanguageLabel(suppressed: style.suppressesCodeLanguage) {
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
            metaRow(texts: texts, style: style)
        }
        .environment(\.colorScheme, style.over?.scheme ?? colorScheme)
    }

    private func metaRow(texts: [String], style: MetaLineStyle) -> some View {
        let collection: CollectionRef? = if !isOnCollectionsOwnShelf, let collectionID = item.collectionID {
            availableCollections.first { $0.id == collectionID }
        } else {
            nil
        }
        return MetaRowLayout(
            textCount: texts.count,
            onPicture: style.onPicture,
            markGivesWayWhenNarrow: markDisplay?.givesWayWhenNarrow == true,
            markUsesShape: markDisplay?.usesShape == true
        ) {
            metaRowLeading(texts: texts, style: style)
            metaRowTrailing(collection: collection, style: style)
        }
        .clipped()
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func metaRowLeading(texts: [String], style: MetaLineStyle) -> some View {
        if let number = shortcutNumber {
            let restingOpacity = (isFocused || isPointed || contrast == .increased) ? 1.0 : 0.72
            Group {
                if let over = style.over {
                    ContentFirstPill(text: "\u{2318}\(number)", ink: over.ink, onPicture: style.onPicture)
                } else {
                    shortcutKeycap(number)
                }
            }
            .opacity(restingOpacity)
            .layoutValue(key: MetaRowRoleKey.self, value: .shortcut)
        }
        if style.onPicture {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(surface.opacity(PictureScrim.pillOpacity))
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.32), lineWidth: 1)
                }
                .layoutValue(key: MetaRowRoleKey.self, value: .sourcePillBackground)
        }
        sourceTile
            .layoutValue(key: MetaRowRoleKey.self, value: .sourceTile)
        ForEach(Array(texts.enumerated()), id: \.offset) { idx, text in
            Text(text)
                .font(.caption2.weight(.medium))
                .foregroundStyle(style.over
                    .map { AnyShapeStyle($0.ink) } ?? AnyShapeStyle(AdaptiveContrast.quiet(contrast)))
                .lineLimit(1)
                .fixedSize()
                .layoutValue(key: MetaRowRoleKey.self, value: .textCandidate(idx))
        }
    }

    @ViewBuilder
    private func metaRowTrailing(collection: CollectionRef?, style: MetaLineStyle) -> some View {
        if markStyle.showsDot, let markDisplay {
            CardMarkDot(display: markDisplay, ring: markRing(style))
                .metaGround(style, surface: surface)
                .layoutValue(key: MetaRowRoleKey.self, value: .mark)
        }
        if style.showsGIF, let over = style.over {
            ContentFirstPill(text: "GIF", ink: over.ink, onPicture: style.onPicture)
                .opacity(playsAnimations ? 0 : 1)
                .animation(Motion.animation(.pestoQuick), value: playsAnimations)
                .layoutValue(key: MetaRowRoleKey.self, value: .gif)
        }
        if hasStateMarks {
            stateMarks
                .metaGround(style, surface: surface)
                .layoutValue(key: MetaRowRoleKey.self, value: .stateMarks)
        }
        if let collection {
            collectionBadgeView(collection, style: style, showsName: true)
                .layoutValue(key: MetaRowRoleKey.self, value: .collectionNamed)
            collectionBadgeView(collection, style: style, showsName: false)
                .layoutValue(key: MetaRowRoleKey.self, value: .collectionIconOnly)
        }
        if style.over == nil, item.type == .image, let category = item.sensitivity {
            sensitivityBadge(category)
                .layoutValue(key: MetaRowRoleKey.self, value: .sensitivityBadge)
        }
    }

    @ViewBuilder
    private func collectionBadgeView(_ collection: CollectionRef, style: MetaLineStyle, showsName: Bool) -> some View {
        if let over = style.over {
            contentFirstCollectionBadge(
                collection, ink: over.ink, onPicture: style.onPicture, showsName: showsName
            )
        } else {
            collectionBadge(collection, showsName: showsName)
        }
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

private enum MetaRowRole: Equatable {
    case none
    case shortcut
    case sourcePillBackground
    case sourceTile
    case textCandidate(Int)
    case mark
    case gif
    case stateMarks
    case collectionNamed
    case collectionIconOnly
    case sensitivityBadge
}

private struct MetaRowRoleKey: LayoutValueKey {
    static let defaultValue: MetaRowRole = .none
}

/// Single-pass horizontal layout for the card footer (X3): instantiates every icon, mark, state badge, and collection
/// pill once instead of 6–10× under `ViewThatFits`, while preserving ADR 0015's exact 5-step width cascade.
private struct MetaRowLayout: Layout {
    let textCount: Int
    let onPicture: Bool
    let markGivesWayWhenNarrow: Bool
    let markUsesShape: Bool

    struct Slots {
        var shortcut: Int?
        var pillBackground: Int?
        var sourceTile: Int?
        var texts: [Int] = []
        var mark: Int?
        var gif: Int?
        var stateMarks: Int?
        var collectionNamed: Int?
        var collectionIconOnly: Int?
        var sensitivityBadge: Int?
    }

    struct Plan {
        let textSlot: Int?
        let namesCollection: Bool
        let showsGIF: Bool
        let showsMark: Bool
    }

    struct Cache {
        var sizes: [CGSize] = []
        var slots = Slots()
    }

    func makeCache(subviews: Subviews) -> Cache {
        var cache = Cache()
        measure(subviews: subviews, into: &cache)
        return cache
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        measure(subviews: subviews, into: &cache)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        if cache.sizes.count != subviews.count { measure(subviews: subviews, into: &cache) }
        let available = proposal.width ?? .infinity
        let plan = choosePlan(availableWidth: available, cache: cache)
        let rowHeight = visibleHeight(for: plan, cache: cache)
        let width: CGFloat = if let proposed = proposal.width, proposed.isFinite {
            proposed
        } else {
            requiredWidth(for: plan, cache: cache)
        }
        return CGSize(width: width, height: rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        if cache.sizes.count != subviews.count { measure(subviews: subviews, into: &cache) }
        let plan = choosePlan(availableWidth: bounds.width, cache: cache)
        let offscreen = CGPoint(x: bounds.maxX + 10_000, y: bounds.midY)
        var placed: Set<Int> = []
        var x = bounds.minX

        func place(_ idx: Int, at originX: CGFloat, size: CGSize) {
            let y = bounds.midY - size.height / 2
            subviews[idx].place(at: CGPoint(x: originX, y: y), proposal: ProposedViewSize(size))
            placed.insert(idx)
        }

        if let sIdx = cache.slots.shortcut {
            let s = cache.sizes[sIdx]
            place(sIdx, at: x, size: s)
            x += s.width + 6
        }

        let sourceGroupSize = sourceGroupDimensions(textSlot: plan.textSlot, cache: cache)
        if let pillIdx = cache.slots.pillBackground, onPicture {
            place(pillIdx, at: x, size: sourceGroupSize)
        }
        var innerX = x + (onPicture ? 5 : 0)
        if let tileIdx = cache.slots.sourceTile {
            let s = cache.sizes[tileIdx]
            place(tileIdx, at: innerX, size: s)
            innerX += s.width + 5
        }
        if let textIdx = plan.textSlot {
            place(textIdx, at: innerX, size: cache.sizes[textIdx])
        }

        let trailing = trailingIndices(for: plan, slots: cache.slots)
        let trailingWidth = trailing.reduce(CGFloat(0)) { $0 + cache.sizes[$1].width }
            + CGFloat(max(0, trailing.count - 1)) * 6
        var trailX = max(x + sourceGroupSize.width + 4, bounds.maxX - trailingWidth)
        for idx in trailing {
            let s = cache.sizes[idx]
            place(idx, at: trailX, size: s)
            trailX += s.width + 6
        }

        for idx in subviews.indices where !placed.contains(idx) {
            subviews[idx].place(at: offscreen, proposal: .zero)
        }
    }

    private func measure(subviews: Subviews, into cache: inout Cache) {
        var slots = Slots()
        var textPairs: [(Int, Int)] = []
        var sizes: [CGSize] = []
        sizes.reserveCapacity(subviews.count)
        for (idx, view) in subviews.enumerated() {
            let role = view[MetaRowRoleKey.self]
            assign(role: role, index: idx, to: &slots, textPairs: &textPairs)
            sizes.append(role == .sourcePillBackground ? .zero : view.sizeThatFits(.unspecified))
        }
        slots.texts = textPairs.sorted { $0.0 < $1.0 }.map(\.1)
        cache.sizes = sizes
        cache.slots = slots
    }

    private func assign(role: MetaRowRole, index: Int, to slots: inout Slots, textPairs: inout [(Int, Int)]) {
        switch role {
        case .shortcut: slots.shortcut = index
        case .sourcePillBackground: slots.pillBackground = index
        case .sourceTile: slots.sourceTile = index
        case let .textCandidate(order): textPairs.append((order, index))
        case .mark: slots.mark = index
        case .gif: slots.gif = index
        case .stateMarks: slots.stateMarks = index
        case .collectionNamed: slots.collectionNamed = index
        case .collectionIconOnly: slots.collectionIconOnly = index
        case .sensitivityBadge: slots.sensitivityBadge = index
        case .none: break
        }
    }

    private func choosePlan(availableWidth: CGFloat, cache: Cache) -> Plan {
        let slots = cache.slots
        let hasMark = slots.mark != nil
        let hasGIF = slots.gif != nil
        for textSlot in slots.texts {
            let plan = Plan(textSlot: textSlot, namesCollection: true, showsGIF: hasGIF, showsMark: hasMark)
            if requiredWidth(for: plan, cache: cache) <= availableWidth + 0.5 { return plan }
        }
        let lastText = slots.texts.last
        let iconOnly = Plan(textSlot: lastText, namesCollection: false, showsGIF: hasGIF, showsMark: hasMark)
        if requiredWidth(for: iconOnly, cache: cache) <= availableWidth + 0.5 { return iconOnly }
        let noGIF = Plan(textSlot: lastText, namesCollection: false, showsGIF: false, showsMark: hasMark)
        if requiredWidth(for: noGIF, cache: cache) <= availableWidth + 0.5 { return noGIF }
        if markGivesWayWhenNarrow {
            let noMark = Plan(textSlot: lastText, namesCollection: false, showsGIF: false, showsMark: false)
            if requiredWidth(for: noMark, cache: cache) <= availableWidth + 0.5 { return noMark }
        }
        return Plan(textSlot: nil, namesCollection: false, showsGIF: hasGIF, showsMark: hasMark && markUsesShape)
    }

    private func sourceGroupDimensions(textSlot: Int?, cache: Cache) -> CGSize {
        let tile = cache.slots.sourceTile.map { cache.sizes[$0] } ?? .zero
        let text = textSlot.map { cache.sizes[$0] }
        let contentW = tile.width + (text.map { 5 + $0.width } ?? 0)
        let contentH = max(tile.height, text?.height ?? 0)
        return CGSize(width: contentW + (onPicture ? 10 : 0), height: contentH + (onPicture ? 4 : 0))
    }

    private func trailingIndices(for plan: Plan, slots: Slots) -> [Int] {
        var result: [Int] = []
        if plan.showsMark, let mark = slots.mark { result.append(mark) }
        if plan.showsGIF, let gif = slots.gif { result.append(gif) }
        if let state = slots.stateMarks { result.append(state) }
        if plan.namesCollection, let named = slots.collectionNamed {
            result.append(named)
        } else if let iconOnly = slots.collectionIconOnly {
            result.append(iconOnly)
        }
        if let sens = slots.sensitivityBadge { result.append(sens) }
        return result
    }

    private func requiredWidth(for plan: Plan, cache: Cache) -> CGFloat {
        var width: CGFloat = 0
        if let sIdx = cache.slots.shortcut {
            width += cache.sizes[sIdx].width + 6
        }
        width += sourceGroupDimensions(textSlot: plan.textSlot, cache: cache).width
        let trailing = trailingIndices(for: plan, slots: cache.slots)
        // Matches HStack(spacing: 6) with Spacer(minLength: 4) between sourceLabel and trailing items.
        width += trailing.isEmpty ? 10 : 16
        for (offset, idx) in trailing.enumerated() {
            if offset > 0 { width += 6 }
            width += cache.sizes[idx].width
        }
        return width
    }

    private func visibleHeight(for plan: Plan, cache: Cache) -> CGFloat {
        var height = sourceGroupDimensions(textSlot: plan.textSlot, cache: cache).height
        if let sIdx = cache.slots.shortcut { height = max(height, cache.sizes[sIdx].height) }
        for idx in trailingIndices(for: plan, slots: cache.slots) {
            height = max(height, cache.sizes[idx].height)
        }
        return height
    }
}
