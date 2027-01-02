// SPDX-License-Identifier: MIT
import AppKit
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

/// Deterministic single-winner footer planner (P2-2): replaces `MetaRowLayout`'s 5–8 offscreen `Text` subviews and
/// duplicate collection badges with O(1) cached `NSFont` width measurements while preserving ADR 0015's exact 5-step
/// width cascade.
@MainActor
enum MetaRowPlanner {
    struct Input {
        let availableWidth: CGFloat
        let texts: [String]
        let onPicture: Bool
        let isBold: Bool
        let hasShortcut: Bool
        let shortcutOverPictureOrColor: Bool
        let hasMark: Bool
        let markWidth: CGFloat
        let markGivesWayWhenNarrow: Bool
        let markUsesShape: Bool
        let showsGIF: Bool
        let stateMarksWidth: CGFloat
        let collectionNamedWidth: CGFloat?
        let collectionIconOnlyWidth: CGFloat?
        let sensitivityBadgeWidth: CGFloat?
    }

    struct Plan: Equatable {
        let text: String?
        let namesCollection: Bool
        let showsGIF: Bool
        let showsMark: Bool
    }

    private struct FontMetrics {
        let medium: NSFont
        let semibold: NSFont
        let baseSize: CGFloat
    }

    private final class WidthCache {
        private let cache: NSCache<NSString, NSNumber> = {
            let store = NSCache<NSString, NSNumber>()
            store.countLimit = 2048
            return store
        }()

        private var cachedPointSize: CGFloat = 0
        private var cachedBoldFlag: Bool?
        private var cachedMediumFont: NSFont?
        private var cachedSemiboldFont: NSFont?

        private func fonts(isBold: Bool) -> FontMetrics {
            let baseSize = NSFont.preferredFont(forTextStyle: .caption2).pointSize
            if cachedPointSize != baseSize || cachedBoldFlag != isBold
                || cachedMediumFont == nil || cachedSemiboldFont == nil
            {
                cachedPointSize = baseSize
                cachedBoldFlag = isBold
                cache.removeAllObjects()
                cachedMediumFont = NSFont.systemFont(ofSize: baseSize, weight: isBold ? .semibold : .medium)
                cachedSemiboldFont = NSFont.systemFont(ofSize: baseSize, weight: isBold ? .bold : .semibold)
            }
            return FontMetrics(
                medium: cachedMediumFont ?? NSFont.systemFont(ofSize: baseSize, weight: .medium),
                semibold: cachedSemiboldFont ?? NSFont.systemFont(ofSize: baseSize, weight: .semibold),
                baseSize: baseSize
            )
        }

        func width(of text: String, semibold: Bool = false, isBold: Bool = false) -> CGFloat {
            let pair = fonts(isBold: isBold)
            let key = (semibold ? "s:" : "m:") + text
            if let hit = cache.object(forKey: key as NSString) {
                return CGFloat(hit.doubleValue)
            }
            let font = semibold ? pair.semibold : pair.medium
            let measured = ceil((text as NSString).size(withAttributes: [.font: font]).width)
            cache.setObject(NSNumber(value: Double(measured)), forKey: key as NSString)
            return measured
        }

        func scaleFactor(isBold: Bool) -> CGFloat {
            max(1, fonts(isBold: isBold).baseSize / 10)
        }

        func clear() {
            cache.removeAllObjects()
        }
    }

    private static let widths = WidthCache()

    static func clearCache() {
        widths.clear()
    }

    static func textWidth(_ text: String, semibold: Bool = false, isBold: Bool = false) -> CGFloat {
        widths.width(of: text, semibold: semibold, isBold: isBold)
    }

    static func scaleFactor(isBold: Bool = false) -> CGFloat {
        widths.scaleFactor(isBold: isBold)
    }

    static func plan(_ input: Input) -> Plan {
        let measuredTexts = input.texts.map { ($0, textWidth($0, isBold: input.isBold)) }
        for (candidate, width) in measuredTexts {
            let candidatePlan = Plan(
                text: candidate,
                namesCollection: input.collectionNamedWidth != nil,
                showsGIF: input.showsGIF,
                showsMark: input.hasMark
            )
            if requiredWidth(for: candidatePlan, textWidth: width, input: input) <= input.availableWidth + 0.5 {
                return candidatePlan
            }
        }
        let last = measuredTexts.last
        let iconOnly = Plan(
            text: last?.0,
            namesCollection: false,
            showsGIF: input.showsGIF,
            showsMark: input.hasMark
        )
        if requiredWidth(for: iconOnly, textWidth: last?.1, input: input) <= input.availableWidth + 0.5 {
            return iconOnly
        }
        let noGIF = Plan(
            text: last?.0,
            namesCollection: false,
            showsGIF: false,
            showsMark: input.hasMark
        )
        if requiredWidth(for: noGIF, textWidth: last?.1, input: input) <= input.availableWidth + 0.5 {
            return noGIF
        }
        if input.markGivesWayWhenNarrow {
            let noMark = Plan(
                text: last?.0,
                namesCollection: false,
                showsGIF: false,
                showsMark: false
            )
            if requiredWidth(for: noMark, textWidth: last?.1, input: input) <= input.availableWidth + 0.5 {
                return noMark
            }
        }
        return Plan(
            text: nil,
            namesCollection: false,
            showsGIF: input.showsGIF,
            showsMark: input.hasMark && input.markUsesShape
        )
    }

    static func requiredWidth(for plan: Plan, textWidth: CGFloat?, input: Input) -> CGFloat {
        let scale = scaleFactor(isBold: input.isBold)
        var width: CGFloat = 0
        if input.hasShortcut {
            width += ceil((input.shortcutOverPictureOrColor ? 26 : 24) * scale) + 6
        }
        let sourceContent = CardLayout.sourceTileSize + (textWidth.map { 5 + $0 } ?? 0)
        width += sourceContent + (input.onPicture ? 10 : 0)

        var trailingWidths: [CGFloat] = []
        if plan.showsMark {
            trailingWidths.append(input.markWidth + (input.onPicture ? 10 : 0))
        }
        if plan.showsGIF {
            trailingWidths.append(ceil(29 * scale))
        }
        if input.stateMarksWidth > 0 {
            trailingWidths.append(input.stateMarksWidth + (input.onPicture ? 10 : 0))
        }
        if plan.namesCollection, let named = input.collectionNamedWidth {
            trailingWidths.append(named)
        } else if let iconOnly = input.collectionIconOnlyWidth {
            trailingWidths.append(iconOnly)
        }
        if let sens = input.sensitivityBadgeWidth {
            trailingWidths.append(sens)
        }

        // Matches HStack(spacing: 6) with Spacer(minLength: 4) between sourceGroup and trailing items.
        width += trailingWidths.isEmpty ? 10 : 16
        for (offset, itemWidth) in trailingWidths.enumerated() {
            if offset > 0 { width += 6 }
            width += itemWidth
        }
        return width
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

    private func estimatedStateMarksWidth(scale: CGFloat) -> CGFloat {
        var count = 0
        var total: CGFloat = 0
        if item.expiresAt != nil {
            total += ceil(13 * scale)
            count += 1
        }
        if item.isPinned, item.isTemplate {
            total += ceil(12 * scale)
            count += 1
        }
        if item.pinnedHotkeyIndex != nil {
            total += ceil(24 * scale)
            count += 1
        }
        if showsPin {
            total += ceil(12 * scale)
            count += 1
        }
        guard count > 0 else { return 0 }
        return total + CGFloat(count - 1) * 5
    }

    private func metaRowPlan(
        texts: [String],
        style: MetaLineStyle,
        collection: CollectionRef?,
        imageSensitivity: SensitivityCategory?
    )
    -> MetaRowPlanner.Plan {
        let isBold = legibilityWeight == .bold
        let scale = MetaRowPlanner.scaleFactor(isBold: isBold)
        let collectionPad: CGFloat = style.over != nil ? 12 : 10
        let collectionIcon = ceil(14 * scale)
        let markWidth: CGFloat = markDisplay.map {
            CGFloat($0.dotDiameter + 2 * $0.ringWidth)
        } ?? 13
        return MetaRowPlanner.plan(.init(
            availableWidth: max(0, cardDimensions.width - 20),
            texts: texts,
            onPicture: style.onPicture,
            isBold: isBold,
            hasShortcut: shortcutNumber != nil,
            shortcutOverPictureOrColor: style.over != nil,
            hasMark: markStyle.showsDot && markDisplay != nil,
            markWidth: markWidth,
            markGivesWayWhenNarrow: markDisplay?.givesWayWhenNarrow == true,
            markUsesShape: markDisplay?.usesShape == true,
            showsGIF: style.showsGIF && style.over != nil,
            stateMarksWidth: estimatedStateMarksWidth(scale: scale),
            collectionNamedWidth: collection.map {
                collectionIcon + 3 + MetaRowPlanner.textWidth($0.name, isBold: isBold) + collectionPad
            },
            collectionIconOnlyWidth: collection.map { _ in collectionIcon + collectionPad },
            sensitivityBadgeWidth: imageSensitivity.map {
                ceil(12 * scale) + 3 + MetaRowPlanner.textWidth($0.badgeLabel, semibold: true, isBold: isBold) + 10
            }
        ))
    }

    private func metaRow(texts: [String], style: MetaLineStyle) -> some View {
        let collection: CollectionRef? = if !isOnCollectionsOwnShelf, let collectionID = item.collectionID {
            availableCollections.first { $0.id == collectionID }
        } else {
            nil
        }
        let imageSensitivity: SensitivityCategory? = style.over == nil && item.type == .image ? item.sensitivity : nil
        let plan = metaRowPlan(
            texts: texts, style: style, collection: collection, imageSensitivity: imageSensitivity
        )
        return HStack(alignment: .center, spacing: 6) {
            if let number = shortcutNumber {
                let restingOpacity = (isFocused || isPointed || contrast == .increased) ? 1.0 : 0.72
                Group {
                    if let over = style.over {
                        ContentFirstPill(text: "\u{2318}\(number)", ink: over.ink, onPicture: style.onPicture)
                    } else {
                        shortcutKeycap(number)
                    }
                }
                // At full strength it would be read as the same kind of number as the card's place among the picks.
                .opacity(hasSelection ? restingOpacity * 0.4 : restingOpacity)
                .animation(Motion.animation(.pestoQuick), value: hasSelection)
            }
            HStack(alignment: .center, spacing: 5) {
                sourceTile
                if let winningText = plan.text {
                    Text(winningText)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(style.over
                            .map { AnyShapeStyle($0.ink) } ?? AnyShapeStyle(AdaptiveContrast.quiet(contrast)))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(-1)
                }
            }
            .metaGround(style, surface: surface)

            Spacer(minLength: 4)

            if plan.showsMark, let markDisplay {
                CardMarkDot(display: markDisplay, ring: markRing(style))
                    .metaGround(style, surface: surface)
            }
            if plan.showsGIF, let over = style.over {
                ContentFirstPill(text: "GIF", ink: over.ink, onPicture: style.onPicture)
                    .opacity(playsAnimations ? 0 : 1)
                    .animation(Motion.animation(.pestoQuick), value: playsAnimations)
            }
            if hasStateMarks {
                stateMarks
                    .metaGround(style, surface: surface)
            }
            if let collection {
                collectionBadgeView(collection, style: style, showsName: plan.namesCollection)
            }
            if let category = imageSensitivity {
                sensitivityBadge(category)
            }
        }
        .clipped()
        .accessibilityHidden(true)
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
                .background {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(surface.opacity(PictureScrim.pillOpacity))
                        .overlay {
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.32), lineWidth: 1)
                        }
                }
        } else {
            self
        }
    }
}
