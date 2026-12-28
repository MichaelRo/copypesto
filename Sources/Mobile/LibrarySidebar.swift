// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

struct LibrarySidebar: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.pestoAccent) private var accent
    @ScaledMetric(relativeTo: .title3) private var wordmarkHeight: CGFloat = WordmarkMetrics.baseHeight
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]

    var body: some View {
        List(selection: selection) {
            sidebarLabel(LibraryScope.all.title, systemImage: LibraryScope.all.symbolName).tag(LibraryScope.all)
            sidebarLabel(LibraryScope.pinned.title, systemImage: LibraryScope.pinned.symbolName)
                .tag(LibraryScope.pinned)
            Section("Collections") {
                ForEach(collections, id: \.id) { board in
                    collectionRow(board)
                }
                Button { library.isNamingCollection = true } label: {
                    sidebarLabel("New Collection", systemImage: "plus")
                }
                Button { library.isImportingCollection = true } label: {
                    sidebarLabel("Import Collection\u{2026}", systemImage: "square.and.arrow.down")
                }
            }
        }
        .accessibilityIdentifier(MobileAccessibilityID.sidebar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                WordmarkView(scaledHeight: wordmarkHeight, accent: accent)
                    .padding(.leading, 21)
                    .accessibilityAddTraits(.isHeader)
            }
            .libraryTitleBackgroundHidden()
            ToolbarItem(placement: .primaryAction) {
                LibrarySettingsMenu()
            }
        }
    }

    private var selection: Binding<LibraryScope?> {
        Binding(
            get: { library.filter.scope },
            set: { scope in if let scope { library.filter.scope = scope } }
        )
    }

    private func sidebarLabel(_ title: String, systemImage: String) -> some View {
        Label {
            Text(title).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: systemImage)
        }
    }

    private func collectionRow(_ board: Pinboard) -> some View {
        Label {
            Text(board.name)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            CollectionIcon(symbol: board.symbolName)
                .foregroundStyle(Color(hex: board.colorHex) ?? .secondary)
        }
        .tag(LibraryScope.collection(board.id))
        .contextMenu { CollectionMenu(board: board, collections: collections, allowsHideOnPhone: false) }
        .onDrop(of: [ClipDrag.clipIDType], isTargeted: nil) { providers in
            guard !board.isSmart else { return false }
            return appState.fileDraggedClip(from: providers, into: board.id)
        }
    }
}

struct CollectionMenu: View {
    let board: Pinboard
    var collections: [Pinboard] = []
    var allowsHideOnPhone = false
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @AppStorage(Setting.hiddenMobileCollections) private var hiddenStored: String
    @AppStorage(Setting.lockedCollections) private var lockedStored: String
    @State private var isExporting = false

    private var index: Int? {
        collections.firstIndex(where: { $0.id == board.id })
    }

    var body: some View {
        Button("Edit Collection", systemImage: "pencil") {
            library.presentAfterMenu { library.editingCollection = board }
        }
        if !board.isSmart {
            Button("Export Collection\u{2026}", systemImage: "square.and.arrow.up") {
                guard !isExporting else { return }
                isExporting = true
                Task {
                    defer { isExporting = false }
                    if let url = await appState.exportCollection(board) {
                        await Task.yield()
                        library.sharing = ClipShare(
                            file: url,
                            title: "\(board.name).\(CollectionFileType.fileExtension)"
                        )
                    }
                }
            }
            .disabled(isExporting)
        }
        if let index, collections.count > 1 {
            if index > 0 {
                Button(
                    allowsHideOnPhone ? "Move Left" : "Move Up",
                    systemImage: allowsHideOnPhone ? "arrow.left" : "arrow.up"
                ) {
                    appState.moveCollection(board, direction: -1, among: collections)
                }
            }
            if index + 1 < collections.count {
                Button(
                    allowsHideOnPhone ? "Move Right" : "Move Down",
                    systemImage: allowsHideOnPhone ? "arrow.right" : "arrow.down"
                ) {
                    appState.moveCollection(board, direction: 1, among: collections)
                }
            }
        }
        if !board.isSmart {
            let isLocked = LockedCollections.ids(from: lockedStored).contains(board.id)
            Button(
                isLocked ? "Unlock Collection" : "Lock Collection",
                systemImage: isLocked ? "lock.open" : "lock"
            ) {
                let id = board.id
                Task { _ = await appState.setCollection(id, locked: !isLocked) }
            }
        }
        if allowsHideOnPhone {
            Button("Hide Collection", systemImage: "eye.slash") {
                hiddenStored = HiddenCollections.toggle(board.id, in: hiddenStored)
                appState.writeQuickInsert()
                if library.filter.scope == .collection(board.id) {
                    library.filter.scope = .all
                }
            }
        }
        Divider()
        Button("Delete Collection", systemImage: "trash", role: .destructive) {
            let id = board.id
            Task { await appState.deleteCollection(id) }
        }
    }
}
