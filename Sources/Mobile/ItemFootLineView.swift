// SPDX-License-Identifier: MIT
import CryptoKit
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
            collectionBadge: Self.visibleCollectionBadge(collectionBadge, covered: covered),
            onPicture: onPicture,
            ink: ink,
            showsGIF: !covered && showsGIF,
            trailingMark: covered ? nil : trailingMark,
            trailingSymbol: !covered && item.isTemplate ? "curlybraces" : nil,
            appIcon: sourceApp.flatMap(Self.icon),
            mark: !showsMarkDot ? nil : CardMarkDisplay(
                mark: item.mark,
                differentiateWithoutColor: differentiateWithoutColorOverride ?? differentiateWithoutColor,
                increaseContrast: contrast == .increased
            )
        )
    }
}

extension ItemFootLineView {
    /// ADR 0003: covered cards never expose collection symbol, emoji, or color metadata.
    static func visibleCollectionBadge(_ badge: CardCollectionBadge?, covered: Bool) -> CardCollectionBadge? {
        covered ? nil : badge
    }

    @MainActor private static let icons = NSCache<NSString, UIImage>()

    /// An app's icon, decoded once per app and icon.
    @MainActor
    static func icon(_ entry: SyncAppCatalog.Entry) -> UIImage? {
        // The whole icon's digest: an app's new icon must not hit its old one in the cache.
        let digest = SHA256.hash(data: entry.icon).prefix(8).map { String(format: "%02x", $0) }.joined()
        let key = "\(entry.bundleID)#\(digest)" as NSString
        if let cached = icons.object(forKey: key) { return cached }
        guard let image = UIImage(data: entry.icon) else { return nil }
        icons.setObject(image, forKey: key)
        return image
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
}
