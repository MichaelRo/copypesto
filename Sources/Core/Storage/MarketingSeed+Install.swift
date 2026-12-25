// SPDX-License-Identifier: MIT
#if DEBUG
import Foundation
import SwiftData

public extension MarketingSeed {
    private enum InstallError: LocalizedError {
        case incomplete(UUID)

        var errorDescription: String? {
            switch self {
            case let .incomplete(id): "The stored marketing clip \(id) did not match the fixture."
            }
        }
    }

    static let handoffDeviceID = "marketing-mac"

    @MainActor
    static func install(
        opening: Opening, container: ModelContainer, service: StorageService, showsHandoff: Bool = false
    ) async throws
    -> Int {
        let context = ModelContext(container)
        let entries = captures(opening: opening)
        let existingBoards = try Set(context.fetch(FetchDescriptor<Pinboard>()).map(\.id))
        for (index, collection) in collections.enumerated() where !existingBoards.contains(collection.id) {
            context.insert(Pinboard(
                id: collection.id,
                name: collection.name,
                symbolName: collection.symbol,
                colorHex: collection.colorHex,
                sortOrder: index
            ))
        }
        try context.saveOrRollback()

        let existingClips = try Set(context.fetch(FetchDescriptor<ClipboardItem>()).map(\.id))
        for entry in entries where !existingClips.contains(entry.id) {
            try await service.ingest(
                entry.capture, preferredItemID: entry.id, rewritesText: false,
                popsLookalikePicture: false, collectionID: entry.collectionID, screensExplicitLinks: false
            )
        }
        await service.waitForBackgroundWork()
        await service.clearModelContext()

        let completed = ModelContext(container)
        let items = try Dictionary(uniqueKeysWithValues: completed.fetch(FetchDescriptor<ClipboardItem>()).map { (
            $0.id,
            $0
        ) })
        let boards = try Set(completed.fetch(FetchDescriptor<Pinboard>()).map(\.id))
        let catalog = Dictionary(uniqueKeysWithValues: sourceApps.map { ($0.bundleID, $0) })
        for entry in entries {
            guard let item = items[entry.id], item.collectionID == entry.collectionID,
                  boards.contains(entry.collectionID) else { throw InstallError.incomplete(entry.id) }
            guard let bundleID = entry.capture.sourceBundleID else { continue }
            guard let app = catalog[bundleID],
                  item.sourceBundleID == bundleID,
                  item.sourceDominantColorHex == app.dominantColorHex else { throw InstallError.incomplete(entry.id) }
        }

        let guideID = Clip.guide.id
        try service.linkPreviews.save(
            MarketingPicture.photo("pine-nuts.jpg", otherwise: MarketingPicture.guidePreview), for: guideID
        )
        // The picture is here, so nothing is left to fetch: with the setting on, the card shows it.
        AppDefaults.store.set(true, for: Setting.linkPreviews)
        items.values.filter { $0.type == .url }.forEach {
            $0.linkPreviewFetched = true
            $0.linkPreviewVersion = ClipboardItem.currentLinkPreviewVersion
        }
        items[guideID]?.updateMetadata {
            $0.ogTitle = "Pesto User Guide"
            $0.ogSiteName = "copypesto.net"
        }
        items[Clip.gate.id]?.isPinned = true
        if showsHandoff { items[Clip.gate.id]?.syncOrigin = handoffDeviceID }
        if storeScene == .synced { items.values.forEach { $0.syncOrigin = handoffDeviceID } }
        if let snippet = items[Clip.snippet.id] {
            // Keep the template in Dinner without asking the app to create an extra smart collection.
            snippet.customTitle = snippetTitle
            snippet.isPinned = true
            snippet.pinnedHotkeyIndex = 1
        }
        try completed.saveOrRollback()
        return entries.count
    }
}
#endif
