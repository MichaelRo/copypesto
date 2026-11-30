// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

struct LibraryToolbar: ToolbarContent {
    let showsSettings: Bool
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]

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

    var body: some ToolbarContent {
        if library.filter.scope == .all, !library.isSearching {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) {
                    Image("LibraryBasil")
                        .resizable()
                        .frame(width: 22, height: 22)
                        .accessibilityHidden(true)
                    Text("Pesto")
                        .font(.headline.weight(.semibold))
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        }
        if showsSettings {
            ToolbarItem(placement: .topBarLeading) {
                Button("Settings", systemImage: "gearshape") { library.showsSettings = true }
                    .accessibilityIdentifier(MobileAccessibilityID.settingsButton)
                    .contextMenu {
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
                    }
            }
        }
        if library.isSelecting {
            ToolbarItem(placement: .primaryAction) {
                Button("Done") { library.endSelection() }
                    .bold()
            }
        } else {
            if appState.hasSupportedPasteboardContent, !appState.isHistoryLocked {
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
                    .accessibilityLabel(Text("Paste"))
                    .accessibilityIdentifier(MobileAccessibilityID.toolbarPasteButton)
                }
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Select Clips", systemImage: "checklist.checked") {
                    library.beginSelection()
                }
                .accessibilityIdentifier(MobileAccessibilityID.selectClipsButton)
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                Button(createsSnippet ? "New Snippet" : "New Note", systemImage: "plus") {
                    if createsSnippet { library.beginNewSnippet() } else { library.isComposing = true }
                }
                .accessibilityIdentifier(MobileAccessibilityID.newNoteButton)
                .contextMenu {
                    Button("New Note", systemImage: "note.text") {
                        library.noteSavesToAll = createsSnippet
                        library.isComposing = true
                    }
                    Button("New Snippet", systemImage: "curlybraces") { library.beginNewSnippet() }
                }
            }
        }
    }
}

enum LibraryTitle {
    static func text(for scope: LibraryScope, collections: [Pinboard]) -> String {
        switch scope {
        case .all: "Pesto"
        case .pinned: scope.title
        case let .collection(id): collections.first { $0.id == id }?.name ?? scope.title
        }
    }
}
