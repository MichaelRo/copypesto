// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

struct LibraryToolbar: ToolbarContent {
    let showsSettings: Bool
    var barMaxX: CGFloat?
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.pestoAccent) private var accent
    @AppStorage(Setting.appTheme) private var theme: String
    @AppStorage(Setting.appThemeDark) private var darkTheme: String
    @AppStorage(Setting.accentColorHex) private var accentColorHex: String
    @ScaledMetric(relativeTo: .title3) private var wordmarkHeight: CGFloat = WordmarkMetrics.baseHeight
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]
    @State private var idealTitleWidth: CGFloat = 0

    private var estimatedTitleMinX: CGFloat {
        showsSettings
            ? LibraryTitleRoom.barMargin + LibraryTitleRoom.controlWidth + LibraryTitleRoom.controlSpacing
            : LibraryTitleRoom.barMargin
    }

    private var showsPaste: Bool {
        appState.hasSupportedPasteboardContent && !appState.isHistoryLocked
    }

    private var resolvedAccentHex: String {
        MobileTheme.resolve(
            accent: accentColorHex, theme: theme, darkTheme: darkTheme, isDark: colorScheme == .dark
        ).accentHex
    }

    private var targetCollectionID: UUID? {
        library.targetCollectionID(in: collections)
    }

    private var createsSnippet: Bool {
        if case let .collection(id) = library.filter.scope {
            return id == PredicateRuleSet.snippetsCollectionID ||
                collections.first(where: { $0.id == id })?.isSnippetsSmartCollection == true
        }
        return false
    }

    private var everythingIsSelected: Bool {
        library.selectsEveryVisibleResult
    }

    @ToolbarContentBuilder
    private var selectionItems: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(everythingIsSelected ? "Deselect All" : "Select All") {
                if everythingIsSelected {
                    library.selectedClipIDs = []
                } else {
                    library.selectAll(library.visibleResultIDs)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .disabled(library.visibleResultIDs.isEmpty)
            .accessibilityIdentifier(MobileAccessibilityID.selectAllButton)
        }
        ToolbarItem(placement: .principal) {
            Text("\(library.selectedClipIDs.count) clips selected")
                .font(.headline)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
        }
        ToolbarItem(placement: .primaryAction) {
            Button("Done") { library.endSelection() }
                .bold()
        }
    }

    var body: some ToolbarContent {
        if library.isSelecting {
            selectionItems
        } else {
            browsingItems
        }
    }

    @ToolbarContentBuilder
    private var browsingItems: some ToolbarContent {
        if showsSettings {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Button("Keyboard & AutoFill", systemImage: "keyboard") {
                        library.settingsDestination = .keyboard
                        library.showsSettings = true
                    }
                    Button("Set Up Keyboard & AutoFill\u{2026}", systemImage: "text.badge.checkmark") {
                        library.showsQuickInsertSetup = true
                    }
                    Button("Sync", systemImage: "arrow.triangle.2.circlepath") {
                        library.settingsDestination = .sync
                        library.showsSettings = true
                    }
                } label: {
                    Label("Settings", systemImage: "gearshape")
                } primaryAction: {
                    library.showsSettings = true
                }
                .accessibilityIdentifier(MobileAccessibilityID.settingsButton)
            }
        }
        ToolbarItem(placement: .topBarLeading) {
            titleView
                .transaction { $0.animation = nil }
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(MobileAccessibilityID.libraryTitle)
        }
        .libraryTitleBackgroundHidden()
        if showsPaste {
            ToolbarItem(placement: .primaryAction) {
                PasteButton(supportedContentTypes: ItemProviderCapture.acceptedTypes) { providers in
                    let viewed = targetCollectionID
                    let destination = viewed ?? appState.resolvedDefaultPasteCollectionID()
                    Task {
                        await appState.add(
                            from: providers, method: .paste, into: destination,
                            assignCollectionOnlyIfUnfiled: viewed == nil
                        )
                    }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
                .tint(accent)
                .id(resolvedAccentHex)
                .accessibilityLabel(Text("Paste"))
                .accessibilityIdentifier(MobileAccessibilityID.toolbarPasteButton)
            }
            .libraryTitleBackgroundHidden()
            if #available(iOS 26, *) {
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button("Select Clips", systemImage: "checklist.checked") {
                library.beginSelection()
            }
            .accessibilityIdentifier(MobileAccessibilityID.selectClipsButton)
        }
        if #available(iOS 26, *) {
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button("New Note", systemImage: "note.text") {
                    library.noteSavesToAll = createsSnippet
                    library.isComposing = true
                }
                Button("New Snippet", systemImage: "curlybraces") {
                    library.beginNewSnippet()
                }
            } label: {
                Label(createsSnippet ? "New Snippet" : "New Note", systemImage: "plus")
            } primaryAction: {
                if createsSnippet {
                    library.beginNewSnippet()
                } else {
                    library.noteSavesToAll = false
                    library.isComposing = true
                }
            }
            .accessibilityIdentifier(MobileAccessibilityID.newNoteButton)
        }
    }

    @ViewBuilder
    private var titleView: some View {
        let sidebarVisible = !showsSettings
        if LibraryTitle.showsWordmark(for: library.filter.scope, sidebarVisible: sidebarVisible) {
            let size = WordmarkMetrics.size(scaledHeight: wordmarkHeight)
            Image("PestoWordmark")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: size.width, height: size.height)
                .fixedSize()
                .foregroundStyle(accent)
                .accessibilityLabel(Text("Pesto"))
        } else {
            let title = LibraryTitle.text(
                for: library.filter.scope, collections: collections, sidebarVisible: sidebarVisible
            )
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.8)
                .truncationMode(.tail)
                .frame(
                    width: LibraryTitleRoom.width(
                        ideal: idealTitleWidth, titleMinX: estimatedTitleMinX, barMaxX: barMaxX, showsPaste: showsPaste
                    ),
                    alignment: .leading
                )
                .background {
                    Text(title)
                        .font(.title3.weight(.bold))
                        .lineLimit(1)
                        .fixedSize()
                        .hidden()
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { idealTitleWidth = ceil($0) }
                }
        }
    }
}

enum LibraryTitle {
    static func showsWordmark(for scope: LibraryScope, sidebarVisible: Bool = false) -> Bool {
        scope == .all && !sidebarVisible
    }

    static func text(for scope: LibraryScope, collections: [Pinboard], sidebarVisible: Bool = false) -> String {
        switch scope {
        case .all: sidebarVisible ? scope.title : "Pesto"
        case .pinned: scope.title
        case let .collection(id): collections.first { $0.id == id }?.name ?? scope.title
        }
    }
}

extension ToolbarContent {
    @ToolbarContentBuilder
    func libraryTitleBackgroundHidden() -> some ToolbarContent {
        if #available(iOS 26, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}
