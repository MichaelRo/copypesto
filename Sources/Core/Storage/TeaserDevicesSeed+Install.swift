// SPDX-License-Identifier: MIT
#if DEBUG
import Foundation
import SwiftData

public extension TeaserDevicesSeed {
    @MainActor
    static func install(
        container: ModelContainer,
        service: StorageService,
        showsHandoff: Bool = true
    ) async throws
    -> Int {
        let context = ModelContext(container)
        let entries = captures()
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
                entry.capture,
                preferredItemID: entry.id,
                rewritesText: false,
                popsLookalikePicture: false,
                collectionID: entry.collectionID,
                screensExplicitLinks: false
            )
        }
        await service.waitForBackgroundWork()
        await service.clearModelContext()

        let completed = ModelContext(container)
        let items = try Dictionary(uniqueKeysWithValues: completed.fetch(FetchDescriptor<ClipboardItem>()).map {
            ($0.id, $0)
        })
        items[gateID]?.isPinned = true
        if let snippet = items[snippetID] {
            snippet.customTitle = snippetTitle
            snippet.isPinned = true
            snippet.pinnedHotkeyIndex = 1
        }
        if showsHandoff {
            for syncedID in [flightTimeID, gateID, boardingPassID, trackingID] {
                items[syncedID]?.syncOrigin = handoffDeviceID
            }
        }
        try completed.saveOrRollback()
        return entries.count
    }
}
#endif
