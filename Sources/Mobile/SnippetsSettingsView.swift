// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

/// Settings → Snippets (iOS): manage snippets, add starter templates, and restore or show the Snippets smart
/// collection.
struct SnippetsSettingsView: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(\.pestoAccent) private var accent
    @Query(filter: #Predicate<ClipboardItem> { $0.isPinned }) private var pinnedItems: [ClipboardItem]
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]
    @AppStorage(Setting.hiddenMobileCollections) private var hiddenCollectionsStored: String
    @AppStorage(Setting.rememberFillIns) private var remembersFillIns: Bool

    @State private var isCreatingSnippet = false

    private var snippets: [ClipboardItem] {
        pinnedItems.filter(\.isTemplate).sorted { $0.timestamp > $1.timestamp }
    }

    private var starters: [SnippetStarter] {
        let existing = Set(snippets.map { $0.displayPreviewText.trimmingCharacters(in: .whitespacesAndNewlines) })
        return SnippetStarters.all.filter { !existing.contains($0.text) }
    }

    private var snippetsCollection: Pinboard? {
        collections.first { $0.id == PredicateRuleSet.snippetsCollectionID || $0.isSnippetsSmartCollection }
    }

    private var isCollectionHidden: Bool {
        let hiddenIDs = HiddenCollections.ids(from: hiddenCollectionsStored)
        return hiddenIDs.contains(PredicateRuleSet.snippetsCollectionID)
            || snippetsCollection.map { hiddenIDs.contains($0.id) } == true
    }

    private var isCollectionVisibleInLibrary: Bool {
        snippetsCollection != nil && !isCollectionHidden
    }

    var body: some View {
        Form {
            Section {
                if snippets.isEmpty {
                    Text("No snippets yet. Create one or add a starter below.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(snippets) { snippet in
                        VStack(alignment: .leading, spacing: 2) {
                            let title = snippet.customTitle ?? snippet.displayPreviewText
                            Text(title)
                                .lineLimit(1)
                            if snippet.customTitle != nil {
                                Text(snippet.displayPreviewText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .onDelete(perform: removeSnippets)
                }
                Button {
                    isCreatingSnippet = true
                } label: {
                    Label("New Snippet\u{2026}", systemImage: "plus")
                }
            } header: {
                Text("Your Snippets")
            } footer: {
                Text("Snippets use {{placeholders}} that Pesto fills in when you paste or insert from the keyboard.")
            }

            Section {
                if isCollectionVisibleInLibrary {
                    LabeledContent("Snippets Collection", value: String(localized: "Visible"))
                    Button("Hide from Library") {
                        hideSnippetsCollection()
                    }
                } else {
                    Button("Show Snippets Collection in Library") {
                        showSnippetsCollection()
                    }
                }
            } header: {
                Text("Collection")
            } footer: {
                Text("Shows the smart Snippets collection in your library beside your other collections.")
            }

            if !starters.isEmpty {
                Section {
                    ForEach(starters) { starter in
                        Button {
                            Task { await addStarter(starter) }
                        } label: {
                            LabeledContent(starter.name, value: String(localized: "Add"))
                        }
                    }
                } header: {
                    Text("Starters")
                }
            }

            Section {
                Toggle("Remember fill-in answers", isOn: $remembersFillIns)
            }
        }
        .tint(accent)
        .navigationTitle("Snippets")
        .presentsInSettings(isCreatingSnippet)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isCreatingSnippet) {
            MobileSnippetEditorView(target: LibraryModel.SnippetEditorTarget(initialText: ""))
        }
    }

    private func showSnippetsCollection() {
        let targetID = PredicateRuleSet.snippetsCollectionID
        if HiddenCollections.ids(from: hiddenCollectionsStored).contains(targetID) {
            hiddenCollectionsStored = HiddenCollections.toggle(targetID, in: hiddenCollectionsStored)
        }
        if let board = snippetsCollection,
           HiddenCollections.ids(from: hiddenCollectionsStored).contains(board.id)
        {
            hiddenCollectionsStored = HiddenCollections.toggle(board.id, in: hiddenCollectionsStored)
        }
        Task {
            try? await appState.unlockedStorage?.restoreSnippetsCollection()
            appState.writeQuickInsert()
        }
    }

    private func hideSnippetsCollection() {
        let id = snippetsCollection?.id ?? PredicateRuleSet.snippetsCollectionID
        if !HiddenCollections.ids(from: hiddenCollectionsStored).contains(id) {
            hiddenCollectionsStored = HiddenCollections.toggle(id, in: hiddenCollectionsStored)
        }
        appState.writeQuickInsert()
    }

    private func addStarter(_ starter: SnippetStarter) async {
        _ = await appState.createSnippet(title: starter.name, text: starter.text)
        try? await appState.unlockedStorage?.ensureSnippetsCollection()
        appState.writeQuickInsert()
    }

    private func removeSnippets(at offsets: IndexSet) {
        let ids = offsets.map { snippets[$0].id }
        Task {
            try? await appState.unlockedStorage?.setPinned(ids: ids, pinned: false)
            appState.writeQuickInsert()
        }
    }
}
