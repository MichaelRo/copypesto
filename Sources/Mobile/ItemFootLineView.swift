// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct ItemFootLineView: View {
    let item: ClipboardItem
    var onPicture = false
    var ink: Color?
    var showsGIF = false
    var showsTitleOnFace = false
    var hidesTitle = false
    var trailingMark: String?
    var collectionBadge: CardCollectionBadge?
    /// A covered card (screen share, Hide Clip Contents, the content filter's blur) draws only what `CoverFacts`
    /// allows: its age, never the app's name or tile (ADR 0003).
    var covered = false
    @Environment(\.clipRevision) private var revision
    @Environment(\.cardClock) private var clock
    @Environment(\.peerDeviceNames) private var peerDeviceNames
    @Environment(\.sourceAppCatalog) private var sourceApps
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.differentiateWithoutColorOverride) private var differentiateWithoutColorOverride
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.cardShowsMarkDot) private var showsMarkDot
    @Environment(\.cardFootReserve) private var footReserve

    var body: some View {
        let sourceApp = covered ? nil : sourceApps?.entry(for: item.sourceAppLook.bundleID)
        CardFootLineView(
            line: covered
                ? CardFootLineView.coveredLine(for: item, now: clock ?? .now)
                : CardFootLineView.line(
                    for: item, now: clock ?? .now, device: CardFootLineView.device,
                    showsTitleOnFace: showsTitleOnFace, hidesTitle: hidesTitle,
                    peerDeviceNames: peerDeviceNames, sourceApp: sourceApp
                ),
            isPinned: !covered && (revision?.isPinned ?? item.isPinned),
            // Beside the Copy button a narrow GIF card has no room for both glyphs and its age.
            collectionBadge: footReserve > 0 && showsGIF
                ? nil : Self.visibleCollectionBadge(collectionBadge, covered: covered),
            onPicture: onPicture,
            ink: ink,
            showsGIF: !covered && showsGIF,
            trailingMark: covered ? nil : trailingMark,
            trailingSymbol: !covered && item.isTemplate ? "curlybraces" : nil,
            appIcon: sourceApp.flatMap { Self.icon($0, catalogRevision: sourceApps?.revision ?? 0) },
            mark: !showsMarkDot ? nil : CardMarkDisplay(
                mark: item.mark,
                differentiateWithoutColor: differentiateWithoutColorOverride ?? differentiateWithoutColor,
                increaseContrast: contrast == .increased
            )
        )
        .padding(.trailing, footReserve)
    }
}

extension ItemFootLineView {
    /// ADR 0003: covered cards never expose collection symbol, emoji, or color metadata.
    static func visibleCollectionBadge(_ badge: CardCollectionBadge?, covered: Bool) -> CardCollectionBadge? {
        covered ? nil : badge
    }

    @MainActor private static let icons: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = SourceAppCatalogStore.maxEntries
        return cache
    }()

    @MainActor
    static func clearIconCache() {
        icons.removeAllObjects()
    }

    @MainActor
    static func icon(_ entry: SyncAppCatalog.Entry) -> UIImage? {
        icon(entry, catalogRevision: 0)
    }

    /// An app's icon, decoded once per `(bundleID, catalogRevision, byteCount)` with `preparingForDisplay()` — O(1)
    /// lookup without per-frame SHA256 hashing on `@MainActor` (I1).
    @MainActor
    static func icon(_ entry: SyncAppCatalog.Entry, catalogRevision: Int) -> UIImage? {
        let key = "\(entry.bundleID)#\(catalogRevision)#\(entry.icon.count)" as NSString
        if let cached = icons.object(forKey: key) { return cached }
        guard let raw = UIImage(data: entry.icon) else { return nil }
        let prepared = raw.preparingForDisplay() ?? raw
        icons.setObject(prepared, forKey: key)
        return prepared
    }
}

extension CardFootLineView {
    /// The foot of a covered card: the age from `CoverFacts` and nothing else (ADR 0003). No app, no device, no title.
    static func coveredLine(for item: ClipboardItem, now: Date) -> CardFootLine {
        let facts = CoverFacts(item: item, number: nil, inCollection: false, now: now)
        return CardFootLine(symbol: nil, texts: [facts.age])
    }

    static func line(
        for item: ClipboardItem, now: Date, device: CardFootLine.Device, showsTitleOnFace: Bool = false,
        hidesTitle: Bool = false, peerDeviceNames: [String: String] = [:], sourceApp: SyncAppCatalog.Entry? = nil
    )
    -> CardFootLine {
        CardFootLine.make(
            CardFootLine.origin(of: item, peerDeviceNames: peerDeviceNames, sourceApp: sourceApp),
            title: hidesTitle ? nil : item.customTitle,
            age: CardAge.text(for: item, inCollection: false, now: now),
            device: device,
            showsTitleOnFace: showsTitleOnFace
        )
    }
}

extension EnvironmentValues {
    @Entry var clipRevision: ClipCard.Revision?
    /// The minute the grid last ticked (`LibraryGrid`), so every visible card's age moves together without a timer
    /// each.
    @Entry var cardClock: Date?
    @Entry var peerDeviceNames: [String: String] = [:]
    /// The apps other devices named (ADR 0013); a card shows the app's icon from it.
    @Entry var sourceAppCatalog: SourceAppCatalogStore?
    /// False where the card's tab and tint both show its mark (`MarkStyle.showsDot`, ADR 0015).
    @Entry var cardShowsMarkDot = true
    /// Room the foot line leaves at its end for the card's Copy button (`CardCopyButton`).
    @Entry var cardFootReserve: CGFloat = 0
    /// Room the card's content leaves at its top end for the pick badge while clips are being picked. The card's own
    /// buttons step aside there too: a tap anywhere picks.
    @Entry var cardPickReserve: CGFloat = 0
}
