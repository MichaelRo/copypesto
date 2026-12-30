// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

/// Settings → Snippets: create and manage pinned items with `{{placeholder}}` syntax.
///
/// Snippets are regular `ClipboardItem` rows (isPinned: true) whose previewText contains
/// at least one `{{...}}` token. They appear in the main grid with a `curlybraces` badge
/// and are expanded at paste time by `TemplateExpander`.
struct SnippetsView: View {
    @Environment(\.pestoAccent) private var accent
    @Query(filter: #Predicate<ClipboardItem> { $0.isPinned }) private var pinnedItems: [ClipboardItem]
    @Query(
        filter: #Predicate<ClipboardItem> { !$0.isPinned && $0.pasteCount >= 3 },
        sort: [SortDescriptor(\ClipboardItem.pasteCount, order: .reverse)]
    ) private var pastedOften: [ClipboardItem]
    @AppStorage(Setting.dismissedSnippetSuggestions) private var dismissedRaw: String
    @AppStorage(Setting.rememberFillIns) private var remembersFillIns: Bool
    @AppStorage(Setting.lockedCollections) private var lockedCollectionsStored: String

    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState: AppState

    /// Kept by the pane, outside the lock's gate, so a draft is still there after the history locks and unlocks.
    @Binding var editor: SnippetEditorDraft?
    @State private var pendingDelete: ClipboardItem?
    @State private var unreadableAlert = false
    let addRequest: Int

    private var dismissed: Set<String> {
        Set(dismissedRaw.split(separator: "\n").map(String.init))
    }

    /// Starters that are not already among the snippets (by text) and have not been dismissed.
    private var starters: [SnippetStarter] {
        let have = Set(snippets.map { $0.displayPreviewText.trimmingCharacters(in: .whitespacesAndNewlines) })
        return SnippetStarters.all.filter { !dismissed.contains($0.id) && !have.contains($0.text) }
    }

    private var fromYourClips: [SnippetCandidate] {
        let locked = LockedCollections.ids(from: lockedCollectionsStored)
        let visible = pastedOften.filter { !ShortcutClipSearch.isInLockedCollection($0, locked: locked) }
        let candidates = visible.prefix(50).map { item in
            SnippetCandidate(
                id: item.id, text: item.displayPreviewText, pasteCount: item.pasteCount, isPinned: item.isPinned,
                isTextual: item.typeRaw == ClipboardType.text.rawValue || item.typeRaw == ClipboardType.code.rawValue,
                isSecret: item.sensitivityRaw != nil
            )
        }
        return SnippetSuggester.suggestions(from: candidates, dismissed: Set(dismissed.compactMap(UUID.init)))
    }

    private var snippets: [ClipboardItem] {
        let locked = LockedCollections.ids(from: lockedCollectionsStored)
        return pinnedItems.filter { $0.isTemplate && !ShortcutClipSearch.isInLockedCollection($0, locked: locked) }
            .sorted { $0.timestamp > $1.timestamp }
    }

    var body: some View {
        Form {
            Section {
                if let editor, editor.anchorID == nil { editorView(editor) }
                if snippets.isEmpty, editor == nil {
                    emptyState
                }
                ForEach(snippets) { snippet in
                    snippetRow(snippet)
                }
                .onDelete(perform: deleteSnippets)
            } header: {
                Text("Your snippets")
            } footer: {
                if !snippets.isEmpty {
                    Text("Double-click a snippet to edit it. A shortcut such as ⌃1 pastes one in any app.")
                        .pestoCaption()
                }
            }

            if !starters.isEmpty {
                Section {
                    ForEach(starters) { starter in starterRow(starter) }
                } header: {
                    Text("Starters")
                } footer: {
                    Text("Templates to begin with. Each fills in the date or time when you paste it.").pestoCaption()
                }
            }

            if !fromYourClips.isEmpty {
                Section {
                    ForEach(fromYourClips, id: \.id) { candidate in
                        if let editor, editor.anchorID == candidate.id.uuidString {
                            editorView(editor)
                        } else {
                            clipRow(candidate)
                        }
                    }
                } header: {
                    Text("From your clips")
                } footer: {
                    Text("Text you have pasted from the shelf more than twice. Make a snippet to keep it handy.")
                        .pestoCaption()
                }
            }

            Section {
                placeholderReference
            } header: {
                Text("Placeholders you can use")
            }

            Section {
                HStack(spacing: 6) {
                    Toggle(isOn: $remembersFillIns) {
                        Text("Remember fill-in values")
                    }
                    Spacer()
                    InfoPopoverButton(
                        "Remember fill-in values",
                        message: remembersFillIns
                            ? """
                            A snippet starts with what you typed last time. It is kept with the snippet, sealed \
                            like its text.
                            """
                            : "A snippet starts empty every time. What was remembered is erased."
                    )
                }
                .settingsRow("Remember fill-in values")
                .onChange(of: remembersFillIns) { _, remembers in
                    guard !remembers else { return }
                    Task {
                        guard await appState.unlockHistoryIfNeeded() else {
                            remembersFillIns = true
                            return
                        }
                        await appState.attempt("Couldn\u{2019}t erase the remembered values") {
                            try await appState.unlockedStorage?.forgetAllFillIns()
                        }
                    }
                }
            }

            Section {
                suggestionStatistics
            } header: {
                Text("Suggestion statistics")
            } footer: {
                Text("Kept on this Mac, from the suggestions the shelf has shown. Nothing is sent anywhere.")
                    .pestoCaption()
            }
        }
        .formStyle(.grouped)
        .onChange(of: addRequest) { editor = .new() }
        .onAppear {
            if let seedID = appState.pendingSnippetSeed {
                appState.pendingSnippetSeed = nil
                Task {
                    if let texts = await appState.unlockedStorage?.familyTexts(of: seedID),
                       let proposal = TemplateInferrer.propose(from: texts)
                    {
                        editor = .new(text: proposal.template)
                        return
                    }
                    seedFromClip(seedID)
                }
            }
        }
        .confirmationDialog(
            "Delete this snippet?", isPresented: Binding(
                get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Snippet", role: .destructive) {
                if let snippet = pendingDelete { delete(snippet) }
                pendingDelete = nil
            }
            .accessibilityIdentifier(AccessibilityID.deleteSnippetConfirmButton)
        } message: {
            Text("It is removed from your history too. A backup made earlier can still bring it back.")
        }
        .alert("Couldn\u{2019}t open snippet", isPresented: $unreadableAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Its saved data will not open.")
        }
    }

    private var placeholderReference: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 215), spacing: 12)],
                alignment: .leading,
                spacing: 6
            ) {
                ForEach(SnippetDraft.placeholders, id: \.token) { placeholder in
                    HStack(spacing: 6) {
                        Keycap(symbol: placeholder.token)
                            .lineLimit(1)
                            .fixedSize()
                        Text(placeholder.meaning).pestoCaption()
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier(AccessibilityID.snippetPlaceholderMeaning(placeholder.token))
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Placeholders you can use in a snippet")
            HStack(spacing: 8) {
                Text("Filled in when you paste. Add Question\u{2026} in the editor asks one instead.")
                    .pestoCaption()
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if let guide = URL(string: "https://copypesto.net/docs/settings/#snippets") {
                    Link("See the guide", destination: guide)
                        .buttonStyle(.pestoLink)
                        .pestoCaption()
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var suggestionStatistics: some View {
        let summary = SuggestionStats(
            ledger: SuggestionLedger(serialized: AppDefaults.store.value(for: Setting.shelfSuggestionLedger))
        ).summary
        return HStack(alignment: .top, spacing: 12) {
            Text(verbatim: summary)
                .scaledFont(size: 11.5, design: .monospaced)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Copy Summary") { appState.writeText(summary, protected: false) }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .settingsRow("Suggestion statistics")
    }

    /// Seeds the editor with the clip's whole text, never its 500-character preview; a secret is never seeded.
    private func seedFromClip(_ seedID: UUID) {
        if let item = pastedOften.first(where: { $0.id == seedID }) ?? pinnedItems.first(where: { $0.id == seedID }) {
            guard item.sensitivity == nil else { return }
            guard let text = ClipText.full(of: item) else {
                unreadableAlert = true
                return
            }
            editor = .new(text: text, anchorID: item.id.uuidString)
        } else if let item = try? modelContext
            .fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == seedID })).first
        {
            guard item.sensitivity == nil else { return }
            guard let text = ClipText.full(of: item) else {
                unreadableAlert = true
                return
            }
            editor = .new(text: text)
        }
    }

    // MARK: - Sub-views

    private func editorView(_ draft: SnippetEditorDraft) -> some View {
        SnippetEditorView(
            draft: draft, freeShortcutSlot: freeShortcutSlot, onSave: save, onCancel: { editor = nil },
            onDisappear: { latest in if editor?.id == latest.id { editor = latest } }
        )
        .id(draft.id)
    }

    private var emptyState: some View {
        HStack(spacing: 10) {
            Image(systemName: "curlybraces")
                .foregroundStyle(accent)
                .accessibilityHidden(true)
            Text("No snippets yet").fontWeight(.medium)
            Text("Add a snippet with {{placeholders}} to expand at paste time.")
                .pestoCaption()
                .lineLimit(1)
            Spacer()
        }
        .frame(minHeight: 34)
    }

    private func starterRow(_ starter: SnippetStarter) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: starter.name)
                Text(verbatim: starter.blurb).pestoCaption()
            }
            Spacer()
            Button("Add") { addStarter(starter) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier(AccessibilityID.addSnippetStarter(starter.id))
            dismissButton(for: starter.id, name: starter.name)
        }
    }

    private func clipRow(_ candidate: SnippetCandidate) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: String(candidate.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)))
                    .lineLimit(1)
                Text("Pasted \(candidate.pasteCount) times").pestoCaption()
            }
            Spacer()
            Button("Make Snippet") { editor = .new(text: candidate.text, anchorID: candidate.id.uuidString) }
                .buttonStyle(.bordered)
                .controlSize(.small)
            dismissButton(for: candidate.id.uuidString, name: String(candidate.text.prefix(20)))
        }
    }

    private func dismissButton(for id: String, name: String) -> some View {
        Button {
            dismissedRaw = dismissed.union([id]).sorted().joined(separator: "\n")
        } label: {
            Image(systemName: "xmark").font(.caption.weight(.semibold))
        }
        .buttonStyle(.plain)
        .pestoQuiet()
        .accessibilityLabel("Dismiss \(name)")
        .help("Do not suggest this again")
    }

    private func snippetRow(_ snippet: ClipboardItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                let text = SnippetRowText(preview: snippet.displayPreviewText, customTitle: snippet.customTitle)
                SnippetTitleLine(snippet: snippet, title: text.title)
                if !text.body.isEmpty {
                    Text(verbatim: text.body)
                        .scaledFont(size: 12, design: .monospaced)
                        .pestoCaption()
                        .lineLimit(2)
                }
                if let slot = snippet.pinnedHotkeyIndex {
                    HStack(spacing: 4) {
                        Keycap(symbol: "\u{2303}")
                        Keycap(symbol: "\(slot)")
                    }
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 12)
            Button("Edit") { edit(snippet) }
                .accessibilityIdentifier(AccessibilityID.editSnippetButton)
            Button("Delete", role: .destructive) { pendingDelete = snippet }
                .accessibilityIdentifier(AccessibilityID.deleteSnippetButton)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { edit(snippet) }
        .contextMenu {
            Button("Edit\u{2026}") { edit(snippet) }
            Button("Delete", role: .destructive) { pendingDelete = snippet }
        }
    }

    /// The snippet's Clip window, in front of Settings, which stays open and gets the keyboard back (ADR 0016).
    private func edit(_ snippet: ClipboardItem) {
        guard ClipText.full(of: snippet) != nil else {
            unreadableAlert = true
            return
        }
        appState.openTextEditor?(snippet, true)
    }

    // MARK: - Actions

    private func save(_ draft: SnippetEditorDraft) {
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SnippetDraft.evaluate(text) == .ready else { return }
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            guard await appState.unlockHistoryIfNeeded(), let service = unlockedStorage else { return }
            editor = nil
            let id = try? await service.addSnippet(text, title: title.isEmpty ? nil : title)
            if let id, let slot = draft.shortcutSlot {
                await appState.attempt("Couldn\u{2019}t set the shortcut") {
                    try await service.assignFreeHotkeySlot(slot, to: id)
                }
            }
        }
    }

    private var freeShortcutSlot: Int? {
        ShelfSuggestionPolicy.freeSlot(
            assigned: Set(pinnedItems.compactMap(\.pinnedHotkeyIndex)),
            unavailable: appState.hotkeyController.unavailableSlots
        )
    }

    private func addStarter(_ starter: SnippetStarter) {
        guard let service = unlockedStorage else { return }
        Task { _ = try? await service.addSnippet(starter.text, title: starter.name) }
    }

    /// The app's own service, which owns the undo history; a throwaway one would remember nothing.
    private var unlockedStorage: StorageService? {
        guard !appState.isHistoryLockedNow() else { return nil }
        return appState.storageService ?? StorageService(modelContainer: modelContext.container)
    }

    private func deleteSnippets(at offsets: IndexSet) {
        remove(offsets.map { snippets[$0].id })
    }

    private func delete(_ snippet: ClipboardItem) {
        remove([snippet.id])
    }

    /// Through the service, like every delete: one tombstone path, and ⌘Z can bring the snippet back.
    private func remove(_ ids: [UUID]) {
        guard let service = unlockedStorage else { return }
        Task {
            await appState.attempt("Couldn\u{2019}t delete the snippet") {
                _ = try await StorageWork.offMain {
                    try await service.deleteItems(ids: ids, reason: .user)
                }
            }
        }
    }
}

private struct SnippetTitleLine: View {
    let snippet: ClipboardItem
    let title: String
    @State private var extraLines = 0

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: title)
                .fontWeight(.semibold)
                .lineLimit(1)
                .layoutPriority(-1)
            if extraLines > 0 {
                Text("+\(extraLines) lines")
                    .font(.caption2.monospacedDigit())
                    .pestoCaption()
                    .padding(.horizontal, 6)
                    .overlay(Capsule().strokeBorder(.quaternary))
                    .fixedSize()
                    .accessibilityLabel(String(localized: "\(extraLines) more lines"))
            }
        }
        .task(id: "\(snippet.id)-\(snippet.textLength)") {
            extraLines = ClipText.full(of: snippet).map { TextLines.extra(in: $0) } ?? 0
        }
    }
}
