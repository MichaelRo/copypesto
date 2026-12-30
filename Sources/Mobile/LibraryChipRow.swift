// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

struct LibraryChipRow: View {
    var showsScopes = true

    @Environment(LibraryModel.self) private var library
    @Environment(MobileAppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.pestoAccent) private var accent
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]
    @AppStorage(Setting.hiddenMobileCollections) private var hiddenStored: String
    @AppStorage(Setting.lockedCollections) private var lockedStored: String
    @State private var showsCustomDateRange = false
    @State private var collectionForNamePreview: Pinboard?
    @State private var draggingCollectionID: UUID?
    @State private var viewportWidth: CGFloat = 360
    @State private var newCollectionWidth = TouchTarget.minimum

    private var collectionLabelWidth: CGFloat {
        let railInsets = 2 * CardGridLayout.margin
        let buttonInsets = 2 * MobileChipStyle.horizontalInset
        let trailingControl = library.isSearching ? 0 : newCollectionWidth + LibraryChip.spacing
        return min(220, max(TouchTarget.minimum, viewportWidth - railInsets - buttonInsets - trailingControl))
    }

    private var visibleCollections: [Pinboard] {
        let hidden = HiddenCollections.ids(from: hiddenStored)
        return collections.filter { !hidden.contains($0.id) }
    }

    private var availableApps: [SourceApp] {
        library.availableApps(in: appState.historyStore)
    }

    var body: some View {
        let apps = availableApps
        let chipRows = LibraryChip.rows(
            collectionIDs: collections.map(\.id), isSearching: library.isSearching,
            offersAsk: library.canOfferAsk,
            hasAsk: library.filter.hasAsk,
            hiddenIDs: HiddenCollections.ids(from: hiddenStored),
            showsScopes: showsScopes,
            showsFrom: !apps.isEmpty || library.filter.sourceBundleID != nil,
            splitsSearchFilters: true
        )
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(chipRows.enumerated()), id: \.offset) { _, rowChips in
                chipScrollRow(rowChips, apps: apps)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewportWidth = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(MobileAccessibilityID.chipRow)
        .sheet(item: $collectionForNamePreview) { board in
            NavigationStack {
                ScrollView {
                    Text(board.name)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                        .accessibilityIdentifier(MobileAccessibilityID.collectionNamePreview)
                }
                .navigationTitle("Collection Name")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { collectionForNamePreview = nil }
                    }
                }
            }
        }
        .sheet(isPresented: $showsCustomDateRange) {
            CustomDateRangeSheet(
                initial: library.filter.effectiveDateFilter,
                onApply: { range in
                    library.cancelAsk()
                    withAnimation(Motion.animation(.pestoQuick)) {
                        library.filter.chooseDate(range)
                    }
                },
                onClear: {
                    library.cancelAsk()
                    withAnimation(Motion.animation(.pestoQuick)) {
                        library.filter.chooseDate(.all)
                    }
                }
            )
        }
    }

    private func chipScrollRow(_ chips: [LibraryChip], apps: [SourceApp]) -> some View {
        let destinations = Set(visibleCollections.filter { !$0.isSmart }.map(\.id))
        return CollectionChipStrip(
            chips: chips, destinations: destinations, draggingCollectionID: $draggingCollectionID
        ) { chip, isDropTargeted in
            view(for: chip, apps: apps, isDropTargeted: isDropTargeted)
        }
    }

    @ViewBuilder
    private func view(for chip: LibraryChip, apps: [SourceApp], isDropTargeted: Bool) -> some View {
        switch chip {
        case .all, .pinned, .collection, .newCollection, .scopeDivider, .filterDivider:
            scopeChipView(for: chip, isDropTargeted: isDropTargeted)
        case .kind, .when, .from, .sensitive, .otherDevices, .ask, .asked:
            filterChipView(for: chip, apps: apps)
        }
    }

    @ViewBuilder
    private func scopeChipView(for chip: LibraryChip, isDropTargeted: Bool) -> some View {
        switch chip {
        case .all:
            chipButton(chip, label: String(localized: "All"), symbol: "tray.full", isDropTargeted: isDropTargeted)
        case .pinned:
            chipButton(
                chip, label: LibraryScope.pinned.title, symbol: "pin", isDropTargeted: isDropTargeted
            )
        case let .collection(id):
            if let board = collections.first(where: { $0.id == id }) {
                collectionChip(chip, board: board, isDropTargeted: isDropTargeted)
            }
        case .newCollection:
            Button("New Collection", systemImage: "folder.badge.plus") { library.beginNewCollection(with: []) }
                .accessibilityIdentifier(MobileAccessibilityID.newCollectionChip)
                .labelStyle(.iconOnly)
                .buttonStyle(
                    MobileChipStyle(isActive: false, tint: nil, isDropTargeted: isDropTargeted, usesGlass: true)
                )
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newCollectionWidth = $0 }
                .contextMenu {
                    Button("New Collection", systemImage: "plus") {
                        library.presentAfterMenu { library.isNamingCollection = true }
                    }
                    Button("Import Collection\u{2026}", systemImage: "square.and.arrow.down") {
                        library.presentAfterMenu { library.isImportingCollection = true }
                    }
                }
        case .scopeDivider, .filterDivider:
            Rectangle().fill(.separator)
                .frame(width: 1, height: 20)
                .accessibilityHidden(true)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func collectionChip(_ chip: LibraryChip, board: Pinboard, isDropTargeted: Bool) -> some View {
        let isLocked = LockedCollections.ids(from: lockedStored).contains(board.id)
        let isDragSource = draggingCollectionID == board.id
        let visible = visibleCollections
        let currentIndex = visible.firstIndex(where: { $0.id == board.id })
        let button = chipButton(
            chip, label: board.name, symbol: isLocked ? "lock.fill" : board.symbolName,
            tint: Color(hex: board.colorHex), labelWidth: collectionLabelWidth,
            isDimmed: isDragSource, isDropTargeted: isDropTargeted
        )
        .accessibilityValue(isLocked ? String(localized: "Locked") : "")
        .accessibilityActions {
            collectionMoveActions(board: board, visible: visible, currentIndex: currentIndex)
        }
        .modifier(CollectionChipDragModifier(
            canDrag: visible.count > 1,
            board: board,
            isLocked: isLocked,
            accent: accent,
            draggingCollectionID: $draggingCollectionID
        ))
        .onDisappear { draggingCollectionID = nil }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { draggingCollectionID = nil }
        }
        .onChange(of: appState.isHistoryLocked) { _, locked in
            if locked { draggingCollectionID = nil }
        }
        let menu = CollectionMenu(board: board, collections: visibleCollections, allowsHideOnPhone: true)
        if typeSize.isAccessibilitySize {
            button.contextMenu {
                Button("Show Full Name", systemImage: "text.alignleft") {
                    library.presentAfterMenu { collectionForNamePreview = board }
                }
                menu
            }
        } else {
            button.contextMenu {
                menu
            } preview: {
                Text(board.name)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(20)
                    .frame(maxWidth: min(viewportWidth - 2 * CardGridLayout.margin, 360))
                    .accessibilityIdentifier(MobileAccessibilityID.collectionNamePreview)
            }
        }
    }

    @ViewBuilder
    private func filterChipView(for chip: LibraryChip, apps: [SourceApp]) -> some View {
        switch chip {
        case let .kind(type):
            chipButton(chip, label: LibraryScope.kindTitle(type), symbol: type.presentation.symbolName)
        case .when:
            whenMenuChip
        case .from:
            fromMenuChip(apps: apps)
        case .sensitive:
            chipButton(chip, label: String(localized: "Sensitive"), symbol: "eye.slash")
                .accessibilityIdentifier(MobileAccessibilityID.sensitiveChip)
        case .otherDevices:
            chipButton(chip, label: String(localized: "Other Devices"), symbol: "laptopcomputer.and.iphone")
        case .ask:
            askChipButton
        case .asked:
            chipButton(chip, label: library.filter.askedSummary, symbol: "sparkles")
                .accessibilityIdentifier(MobileAccessibilityID.askedChip)
        default:
            EmptyView()
        }
    }

    private var askChipButton: some View {
        let isQuestion = AskHeuristic.looksLikeQuestion(library.query)
        return Button {
            library.startAsk(
                using: { await appState.askPesto($0) },
                isLocked: { appState.isHistoryLockedNow() }
            )
        } label: {
            HStack(spacing: 4) {
                if library.isAsking {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "sparkles").accessibilityHidden(true)
                }
                Text("Ask")
            }
            .foregroundStyle(isQuestion ? accent : .primary)
        }
        .buttonStyle(MobileChipStyle(isActive: false, tint: isQuestion ? accent : nil, usesGlass: true))
        .overlay {
            if isQuestion {
                Capsule().strokeBorder(accent.opacity(0.45), lineWidth: 1)
                    .padding(.vertical, (TouchTarget.minimum - 34) / 2)
            }
        }
        .disabled(library.isAsking)
        .accessibilityLabel(String(localized: "Ask Pesto"))
        .accessibilityInputLabels([Text("Ask"), Text("Ask Pesto")])
        .accessibilityHint(String(localized: "Turns what you typed into filters."))
        .accessibilityIdentifier(MobileAccessibilityID.askChip)
    }

    private var whenMenuChip: some View {
        let active = library.filter.dateFilter != .all
        let label = active ? library.filter.dateFilter.label() : String(localized: "When")
        return searchMenuChip(
            MenuChip(
                chip: .when,
                changes: "Change Date Filter",
                symbol: "calendar",
                id: MobileAccessibilityID.whenChip
            ),
            value: label
        ) {
            whenOption(String(localized: "Any Time"), filter: .all)
            whenOption(String(localized: "Today"), filter: .today)
            whenOption(String(localized: "Yesterday"), filter: .yesterday)
            whenOption(String(localized: "Last 7 Days"), filter: .week)
            whenOption(String(localized: "Last 30 Days"), filter: .month)
            Divider()
            whenOption(String(localized: "Last Hour"), filter: .last(3600))
            whenOption(String(localized: "Last 3 Hours"), filter: .last(3 * 3600))
            whenOption(String(localized: "Last 12 Hours"), filter: .last(12 * 3600))
            Divider()
            Button("Custom Date Range\u{2026}", systemImage: "calendar.badge.plus") {
                library.presentAfterMenu { showsCustomDateRange = true }
            }
        }
    }

    private func whenOption(_ title: String, filter: SearchDateFilter) -> some View {
        Button {
            library.cancelAsk()
            withAnimation(Motion.animation(.pestoQuick)) {
                library.filter.chooseDate(filter)
            }
        } label: {
            if library.filter.dateFilter == filter {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    private func fromMenuChip(apps: [SourceApp]) -> some View {
        let selected = apps.first { $0.bundleID == library.filter.sourceBundleID }
        let active = library.filter.sourceBundleID != nil
        let selectedName = selected?.name
            ?? library.filter.sourceBundleID.flatMap { library.appName(for: $0, in: appState.historyStore) }
        let label = active ? (selectedName ?? String(localized: "Selected App")) : String(localized: "From")
        return searchMenuChip(
            MenuChip(
                chip: .from, changes: "Change Source App Filter", symbol: "app.badge",
                id: MobileAccessibilityID.fromChip
            ),
            value: label
        ) {
            if active {
                Button("Any App") {
                    library.cancelAsk()
                    withAnimation(Motion.animation(.pestoQuick)) {
                        library.filter.chooseSource(nil)
                    }
                }
                Divider()
            }
            ForEach(apps, id: \.bundleID) { app in
                Button {
                    library.cancelAsk()
                    withAnimation(Motion.animation(.pestoQuick)) {
                        library.filter.chooseSource(app.bundleID)
                    }
                } label: {
                    let itemTitle = "\(app.name) \u{00B7} \(app.count)"
                    if library.filter.sourceBundleID == app.bundleID {
                        Label(itemTitle, systemImage: "checkmark")
                    } else {
                        Text(itemTitle)
                    }
                }
            }
        }
    }

    private struct MenuChip {
        let chip: LibraryChip
        let changes: LocalizedStringKey
        let symbol: String
        let id: String
    }

    private func searchMenuChip<Choices: View>(
        _ menu: MenuChip, value: String, @ViewBuilder choices: () -> Choices
    )
    -> some View {
        let active = library.filter.isSelected(menu.chip)
        return HStack(spacing: 4) {
            if active {
                Button {
                    library.cancelAsk()
                    withAnimation(Motion.animation(.pestoQuick)) { library.filter.choose(menu.chip) }
                } label: {
                    Label(value, systemImage: "xmark")
                        .lineLimit(1)
                }
                .buttonStyle(MobileChipStyle(isActive: true, tint: nil, usesGlass: true))
                .accessibilityAddTraits(.isSelected)
                .accessibilityHint(Text("Clears this filter."))
            }
            Menu {
                choices()
            } label: {
                HStack(spacing: 4) {
                    if !active {
                        CollectionIcon(symbol: menu.symbol)
                        Text(value).lineLimit(1)
                    }
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .buttonStyle(MobileChipStyle(isActive: false, tint: nil, usesGlass: true))
            .accessibilityLabel(active ? Text(menu.changes) : Text(value))
            .accessibilityIdentifier(menu.id)
        }
    }
}

private extension LibraryChipRow {
    @ViewBuilder
    func collectionMoveActions(board: Pinboard, visible: [Pinboard], currentIndex: Int?) -> some View {
        if let currentIndex, visible.count > 1 {
            let isRTL = layoutDirection == .rightToLeft
            let canMoveLeft = isRTL ? currentIndex + 1 < visible.count : currentIndex > 0
            let canMoveRight = isRTL ? currentIndex > 0 : currentIndex + 1 < visible.count
            if canMoveLeft {
                Button("Move Left") {
                    appState.moveCollection(board, direction: isRTL ? 1 : -1, among: visible)
                    Announcer.announce(String(localized: "Moved \(board.name) left"))
                }
            }
            if canMoveRight {
                Button("Move Right") {
                    appState.moveCollection(board, direction: isRTL ? -1 : 1, among: visible)
                    Announcer.announce(String(localized: "Moved \(board.name) right"))
                }
            }
        }
    }

    func chipButton(
        _ chip: LibraryChip, label: String, symbol: String, tint: Color? = nil, labelWidth: CGFloat? = nil,
        isDimmed: Bool = false, isDropTargeted: Bool = false
    )
    -> some View {
        let active = library.filter.isSelected(chip)
        return Button {
            draggingCollectionID = nil
            library.cancelAsk()
            if active, chip.isScopeChip {
                library.resortAndScrollToTop()
            } else {
                withAnimation(Motion.animation(.pestoQuick)) { library.filter.choose(chip) }
            }
        } label: {
            HStack(spacing: 4) {
                if active, differentiateWithoutColor {
                    Image(systemName: "checkmark").font(.caption2.weight(.bold)).accessibilityHidden(true)
                }
                CollectionIcon(symbol: symbol)
                    .foregroundStyle(tint.map { active ? $0 : $0.opacity(0.85) } ?? .primary)
                    .accessibilityHidden(true)
                if let labelWidth {
                    Text(label)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: labelWidth, alignment: .leading)
                        .fixedSize(horizontal: true, vertical: false)
                } else {
                    Text(label)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: true)
                }
            }
        }
        .buttonStyle(
            MobileChipStyle(
                isActive: active, tint: tint, isDimmed: isDimmed, isDropTargeted: isDropTargeted, usesGlass: true
            )
        )
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct CollectionChipDragModifier: ViewModifier {
    let canDrag: Bool
    let board: Pinboard
    let isLocked: Bool
    let accent: Color
    @Binding var draggingCollectionID: UUID?

    func body(content: Content) -> some View {
        if canDrag {
            let tint = Color(hex: board.colorHex) ?? accent
            content
                .contentShape(.dragPreview, Capsule())
                .onDrag {
                    draggingCollectionID = board.id
                    return ClipDrag.collectionProvider(for: board.id)
                } preview: {
                    HStack(spacing: 4) {
                        CollectionIcon(symbol: isLocked ? "lock.fill" : board.symbolName)
                            .foregroundStyle(Color(hex: board.colorHex) ?? .primary)
                        Text(board.name).lineLimit(1)
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, MobileChipStyle.horizontalInset)
                    .padding(.vertical, 6)
                    .frame(minHeight: 34)
                    .background(Capsule().fill(tint.opacity(0.18)))
                    .background(Capsule().fill(Color.opaqueSurface))
                    .overlay(Capsule().strokeBorder(tint.opacity(0.55), lineWidth: 1))
                }
        } else {
            content
        }
    }
}
