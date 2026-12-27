// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

struct SettingsHiddenCollectionsSection: View {
    @Environment(MobileAppState.self) private var appState
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]
    @AppStorage(Setting.hiddenMobileCollections) private var hiddenCollectionsStored: String

    var body: some View {
        let hiddenIDs = HiddenCollections.ids(from: hiddenCollectionsStored)
        let hiddenBoards = collections.filter { hiddenIDs.contains($0.id) }
        if !hiddenBoards.isEmpty {
            Section("Hidden Collections") {
                ForEach(hiddenBoards) { board in
                    Button {
                        hiddenCollectionsStored = HiddenCollections.toggle(board.id, in: hiddenCollectionsStored)
                        appState.writeQuickInsert()
                    } label: {
                        LabeledContent(board.name, value: String(localized: "Show"))
                    }
                }
                Button("Show All Collections") {
                    hiddenCollectionsStored = ""
                    appState.writeQuickInsert()
                }
            }
        }
    }
}
