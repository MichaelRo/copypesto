// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

struct LibrarySidebar: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.pestoAccent) private var accent
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(Setting.lockedCollections) private var lockedStored: String
    @ScaledMetric(relativeTo: .title3) private var wordmarkHeight: CGFloat = WordmarkMetrics.baseHeight
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]
    @State private var targetedDrop: SidebarDropTarget?
    @State private var dropCommitCount = 0

    private enum SidebarDropTarget: Equatable {
        case all
        case pinned
        case newCollection
        case collection(UUID)
    }

    var body: some View {
        List(selection: selection) {
            sidebarLabel(LibraryScope.all.title, systemImage: LibraryScope.all.symbolName)
                .tag(LibraryScope.all)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture().onEnded {
                    if library.filter.scope == .all {
                        library.cancelAsk()
                        library.resortAndScrollToTop()
                    }
                })
                .modifier(sidebarDropModifier(target: .all, tint: accent, accepts: true) { providers in
                    appState.unfileDraggedClip(from: providers)
                })
            sidebarLabel(LibraryScope.pinned.title, systemImage: LibraryScope.pinned.symbolName)
                .tag(LibraryScope.pinned)
                .modifier(sidebarDropModifier(target: .pinned, tint: accent, accepts: true) { providers in
                    appState.pinDraggedClip(from: providers)
                })
            Section("Collections") {
                ForEach(collections, id: \.id) { board in
                    collectionRow(board)
                }
                .onMove { source, destination in
                    appState.reorderCollections(fromOffsets: source, toOffset: destination, among: collections)
                }
                Button { library.isNamingCollection = true } label: {
                    sidebarLabel("New Collection", systemImage: "plus")
                }
                .modifier(sidebarDropModifier(target: .newCollection, tint: accent, accepts: true) { providers in
                    appState.beginCollection(fromDraggedClip: providers, in: library)
                })
                Button { library.isImportingCollection = true } label: {
                    sidebarLabel("Import Collection\u{2026}", systemImage: "square.and.arrow.down")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: targetedDrop) { _, new in new != nil }
        .sensoryFeedback(.impact(weight: .light), trigger: dropCommitCount)
        .accessibilityIdentifier(MobileAccessibilityID.sidebar)
        .onChange(of: appState.isHistoryLocked) { _, locked in
            if locked { targetedDrop = nil }
        }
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
            set: { scope in
                if let scope {
                    library.cancelAsk()
                    library.filter.scope = scope
                }
            }
        )
    }

    private func sidebarLabel(_ title: String, systemImage: String) -> some View {
        Label {
            Text(title)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(typeSize.isAccessibilitySize ? 0.9 : 0.85)
                .allowsTightening(true)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: systemImage)
        }
    }

    private func collectionRow(_ board: Pinboard) -> some View {
        let isLocked = LockedCollections.ids(from: lockedStored).contains(board.id)
        let tint = Color(hex: board.colorHex) ?? accent
        let currentIndex = collections.firstIndex(where: { $0.id == board.id })
        return Label {
            Text(board.name)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            CollectionIcon(symbol: isLocked ? "lock.fill" : board.symbolName)
                .foregroundStyle(Color(hex: board.colorHex) ?? .secondary)
        }
        .tag(LibraryScope.collection(board.id))
        .accessibilityValue(isLocked ? String(localized: "Locked") : "")
        .accessibilityActions {
            if let currentIndex, collections.count > 1 {
                if currentIndex > 0 {
                    Button("Move Up") {
                        appState.moveCollection(board, direction: -1, among: collections)
                        Announcer.announce(String(localized: "Moved \(board.name) up"))
                    }
                }
                if currentIndex + 1 < collections.count {
                    Button("Move Down") {
                        appState.moveCollection(board, direction: 1, among: collections)
                        Announcer.announce(String(localized: "Moved \(board.name) down"))
                    }
                }
            }
        }
        .contextMenu { CollectionMenu(board: board, collections: collections, allowsHideOnPhone: false) }
        .modifier(sidebarDropModifier(
            target: .collection(board.id),
            tint: tint,
            accepts: !board.isSmart
        ) { providers in
            appState.fileDraggedClip(from: providers, into: board.id)
        })
    }

    private func sidebarDropModifier(
        target: SidebarDropTarget,
        tint: Color,
        accepts: Bool,
        perform: @escaping ([NSItemProvider]) -> Bool
    )
    -> SidebarRowDropModifier {
        SidebarRowDropModifier(
            isTargeted: targetedDrop == target,
            tint: tint,
            accepts: accepts,
            onHoverChange: { hovering in
                if hovering {
                    if targetedDrop != target { targetedDrop = target }
                } else if targetedDrop == target {
                    targetedDrop = nil
                }
            },
            onPerform: { providers in
                let wasMultiSelect = library.draggingClipIDs.count > 1
                targetedDrop = nil
                library.clearDrag()
                let ok = perform(providers)
                if ok {
                    dropCommitCount &+= 1
                    if wasMultiSelect { library.endSelection() }
                }
                return ok
            }
        )
    }
}

private struct SidebarRowDropModifier: ViewModifier {
    let isTargeted: Bool
    let tint: Color
    let accepts: Bool
    let onHoverChange: (Bool) -> Void
    let onPerform: ([NSItemProvider]) -> Bool

    func body(content: Content) -> some View {
        content
            .listRowBackground(
                isTargeted
                    ? RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(tint.opacity(0.18))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(tint, lineWidth: DragVisualTokens.targetBorderWidth)
                    )
                    : nil
            )
            .animation(Motion.animation(.pestoQuick), value: isTargeted)
            .onDrop(of: [ClipDrag.clipIDType], delegate: SidebarRowDropDelegate(
                accepts: accepts, onHoverChange: onHoverChange, onPerform: onPerform
            ))
    }
}

private struct SidebarRowDropDelegate: DropDelegate {
    let accepts: Bool
    let onHoverChange: (Bool) -> Void
    let onPerform: ([NSItemProvider]) -> Bool

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [ClipDrag.clipIDType])
    }

    func dropEntered(info _: DropInfo) {
        if accepts { onHoverChange(true) }
    }

    /// A `List` row refuses a card's drag that proposes `.move`: the clip flies back and `performDrop` never runs.
    func dropUpdated(info _: DropInfo) -> DropProposal? {
        DropProposal(operation: accepts ? .copy : .forbidden)
    }

    func dropExited(info _: DropInfo) {
        onHoverChange(false)
    }

    func performDrop(info: DropInfo) -> Bool {
        onHoverChange(false)
        guard accepts else { return false }
        return onPerform(info.itemProviders(for: [ClipDrag.clipIDType]))
    }
}

struct CollectionMenu: View {
    let board: Pinboard
    var collections: [Pinboard] = []
    var allowsHideOnPhone = false
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.layoutDirection) private var layoutDirection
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
            let isHorizontalRTL = allowsHideOnPhone && layoutDirection == .rightToLeft
            let canMoveBackward = isHorizontalRTL ? index + 1 < collections.count : index > 0
            let canMoveForward = isHorizontalRTL ? index > 0 : index + 1 < collections.count
            if canMoveBackward {
                Button(
                    allowsHideOnPhone ? "Move Left" : "Move Up",
                    systemImage: allowsHideOnPhone ? "arrow.left" : "arrow.up"
                ) {
                    appState.moveCollection(board, direction: isHorizontalRTL ? 1 : -1, among: collections)
                }
            }
            if canMoveForward {
                Button(
                    allowsHideOnPhone ? "Move Right" : "Move Down",
                    systemImage: allowsHideOnPhone ? "arrow.right" : "arrow.down"
                ) {
                    appState.moveCollection(board, direction: isHorizontalRTL ? -1 : 1, among: collections)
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
