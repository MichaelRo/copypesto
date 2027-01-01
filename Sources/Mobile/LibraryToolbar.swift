// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI
import UIKit

struct LibraryToolbar: ToolbarContent {
    let showsSettings: Bool
    var barMaxX: CGFloat?
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.pestoAccent) private var accent
    @AppStorage(Setting.appTheme) private var theme: String
    @AppStorage(Setting.appThemeDark) private var darkTheme: String
    @AppStorage(Setting.accentColorHex) private var accentColorHex: String
    @ScaledMetric(relativeTo: .title3) private var wordmarkHeight: CGFloat = WordmarkMetrics.baseHeight
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]

    private var estimatedTitleMinX: CGFloat {
        showsSettings
            ? LibraryTitleRoom.barMargin + LibraryTitleRoom.controlWidth + LibraryTitleRoom.controlSpacing
            : LibraryTitleRoom.barMargin
    }

    private var showsPaste: Bool {
        let hasClips = !(appState.historyStore?.items.isEmpty ?? true)
        return hasClips && appState.hasSupportedPasteboardContent && !appState.isHistoryLocked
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
            let showsDeselect = everythingIsSelected
                || (library.visibleResultIDs.isEmpty && !library.selectedClipIDs.isEmpty)
            Button(showsDeselect ? "Deselect All" : "Select All") {
                if everythingIsSelected {
                    let shown = Set(library.visibleResultIDs)
                    library.selection.prune { !shown.contains($0) }
                } else if library.visibleResultIDs.isEmpty {
                    library.selection.clear()
                } else {
                    library.selectAll(library.visibleResultIDs)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .disabled(library.visibleResultIDs.isEmpty && library.selectedClipIDs.isEmpty)
            .accessibilityIdentifier(MobileAccessibilityID.selectAllButton)
        }
        ToolbarItem(placement: .principal) {
            Text("\(CountText.clips(library.selectedClipIDs.count)) selected")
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
                LibrarySettingsMenu()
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
                        await appState.pasteFromToolbar(
                            providers, into: destination, assignCollectionOnlyIfUnfiled: viewed == nil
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
            let isEmpty = library.visibleResultIDs.isEmpty
            let disabledOpacity: Double = {
                if #available(iOS 26, *) {
                    return contrast == .increased ? 0.55 : 0.38
                }
                return 1
            }()
            Button("Select Clips", systemImage: "checklist.checked") {
                library.beginSelection()
            }
            .disabled(isEmpty)
            .opacity(isEmpty ? disabledOpacity : 1)
            .accessibilityIdentifier(MobileAccessibilityID.selectClipsButton)
        }
        if #available(iOS 26, *) {
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button("New Note", systemImage: "note.text") {
                    let savesToAll = createsSnippet
                    library.presentAfterMenu {
                        library.noteSavesToAll = savesToAll
                        library.isComposing = true
                    }
                }
                Button("New Snippet", systemImage: "curlybraces") {
                    library.presentAfterMenu { library.beginNewSnippet() }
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
            WordmarkView(scaledHeight: wordmarkHeight, accent: accent)
        } else {
            let title = LibraryTitle.text(
                for: library.filter.scope, collections: collections, sidebarVisible: sidebarVisible
            )
            let measuredWidth = Self.measuredTitleWidth(title)
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.8)
                .truncationMode(.tail)
                .frame(
                    width: LibraryTitleRoom.width(
                        ideal: measuredWidth, titleMinX: estimatedTitleMinX, barMaxX: barMaxX, showsPaste: showsPaste
                    ),
                    alignment: .leading
                )
        }
    }

    /// Computes title width synchronously from UIKit font metrics so switching scopes never lags 1 frame behind
    /// `.onGeometryChange` (D15).
    private static func measuredTitleWidth(_ title: String) -> CGFloat {
        let base = UIFont.preferredFont(forTextStyle: .title3)
        let font = UIFont.systemFont(ofSize: base.pointSize, weight: .bold)
        return ceil((title as NSString).size(withAttributes: [.font: font]).width)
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
