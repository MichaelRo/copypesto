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
    var trailingMark: String?
    @Environment(\.clipRevision) private var revision
    @Environment(\.cardClock) private var clock
    @Environment(\.peerDeviceNames) private var peerDeviceNames
    @Environment(\.sourceAppCatalog) private var sourceApps
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.differentiateWithoutColorOverride) private var differentiateWithoutColorOverride
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let sourceApp = sourceApps?.entry(for: item.sourceAppLook.bundleID)
        CardFootLineView(
            line: CardFootLineView.line(
                for: item, now: clock ?? .now, device: CardFootLineView.device,
                showsTitleOnFace: showsTitleOnFace, peerDeviceNames: peerDeviceNames, sourceApp: sourceApp
            ),
            isPinned: revision?.isPinned ?? item.isPinned,
            inCollection: (revision.map(\.collectionID) ?? item.collectionID) != nil,
            onPicture: onPicture,
            ink: ink,
            showsGIF: showsGIF,
            trailingMark: trailingMark,
            appIcon: sourceApp.flatMap(Self.icon),
            mark: CardMarkDisplay(
                mark: item.mark,
                differentiateWithoutColor: differentiateWithoutColorOverride ?? differentiateWithoutColor,
                increaseContrast: contrast == .increased
            )
        )
    }
}

extension ItemFootLineView {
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
    static func line(
        for item: ClipboardItem, now: Date, device: CardFootLine.Device, showsTitleOnFace: Bool = false,
        peerDeviceNames: [String: String] = [:], sourceApp: SyncAppCatalog.Entry? = nil
    )
    -> CardFootLine {
        CardFootLine.make(
            CardFootLine.origin(of: item, peerDeviceNames: peerDeviceNames, sourceApp: sourceApp),
            title: item.customTitle,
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
    /// The apps other devices named (ADR 0068); a card shows the app's icon from it.
    @Entry var sourceAppCatalog: SourceAppCatalogStore?
}
