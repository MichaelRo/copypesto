// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI

struct NewClipRootView: View {
    let mode: NewClipWindowController.Mode
    let onClose: () -> Void
    @Environment(AppState.self) private var appState

    var body: some View {
        if let container = appState.historyContainer {
            NewClipView(mode: mode, onClose: onClose)
                .modelContainer(container)
        } else {
            NewClipView(mode: mode, onClose: onClose)
        }
    }
}

struct NewClipView: View {
    let mode: NewClipWindowController.Mode
    let onClose: () -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.pestoAccent) private var accent
    @Query(sort: \Pinboard.sortOrder) private var pinboards: [Pinboard]
    @AppStorage(Setting.screenSharingPrivacy) private var screenSharingPrivacy: Bool
    @AppStorage(Setting.appTheme) private var themeRaw: String
    @AppStorage(Setting.appThemeDark) private var darkThemeRaw: String

    @State private var title = ""
    @State private var text = ""
    @State private var textHandle = SnippetTextHandle()
    @State private var pendingInsertion: SnippetInsertionRequest?
    @State private var selectedCollectionID: UUID?
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(mode: NewClipWindowController.Mode, onClose: @escaping () -> Void) {
        self.mode = mode
        self.onClose = onClose
        if case let .clip(collectionID) = mode {
            _selectedCollectionID = State(initialValue: collectionID)
        }
    }

    private var theme: AppTheme {
        AppTheme.resolve(light: themeRaw, dark: darkThemeRaw, isDark: colorScheme == .dark)
    }

    private var manualCollections: [Pinboard] {
        pinboards.filter { !$0.isSmart }
    }

    private var canSave: Bool {
        guard !isSaving, !appState.isContentCovered(screenSharingPrivacy: screenSharingPrivacy) else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return false }
        if mode == .snippet {
            return SnippetDraft.evaluate(text) == .ready
        }
        return true
    }

    var body: some View {
        Group {
            if appState.isContentCovered(screenSharingPrivacy: screenSharingPrivacy) {
                ClipInspectorCover(close: onClose)
            } else {
                composer
            }
        }
        .frame(minWidth: 420, minHeight: 320)
        .background(Color(hex: theme.groundHex(dark: colorScheme == .dark)) ?? .clear)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(mode == .snippet ? "New Snippet" : "New Clip")
                .font(.headline)

            TextField(
                "Title",
                text: $title,
                prompt: Text(mode == .snippet ? "Snippet title (optional)" : "Title (optional)")
            )
            .textFieldStyle(.roundedBorder)

            ZStack(alignment: .topLeading) {
                Group {
                    if mode == .snippet {
                        SnippetBodyEditor(
                            text: $text,
                            pendingInsertion: $pendingInsertion,
                            focusOnAppear: false,
                            accent: NSColor(accent),
                            font: .systemFont(ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize),
                            highlights: true,
                            handle: textHandle
                        )
                    } else {
                        TextEditor(text: $text)
                            .font(.body)
                            .scrollContentBackground(.hidden)
                    }
                }
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(hex: theme.cardHex(dark: colorScheme == .dark)) ?? Color(.textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
                if text.isEmpty {
                    Text(mode == .snippet ? "Write a snippet with {{placeholders}}\u{2026}" : "Write a clip\u{2026}")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, mode == .snippet ? 6 : 10)
                        .allowsHitTesting(false)
                }
            }
            .frame(minHeight: 140)

            if case .clip = mode, !manualCollections.isEmpty {
                Picker("Collection", selection: $selectedCollectionID) {
                    Text("All").tag(UUID?.none)
                    ForEach(manualCollections) { board in
                        Text(board.name).tag(UUID?.some(board.id))
                    }
                }
                .pickerStyle(.menu)
                .tint(accent)
            } else if mode == .snippet {
                HStack(spacing: 10) {
                    SnippetFieldMenu(
                        insert: { token in pendingInsertion = SnippetInsertionRequest(token: token) },
                        inCardFoot: false,
                        makeQuestion: { pendingInsertion = SnippetInsertionRequest(token: "{{input:Question}}") }
                    )
                    Menu("Starters") {
                        ForEach(SnippetStarters.all) { starter in
                            Button(starter.name) {
                                if title.isEmpty { title = starter.name }
                                textHandle.show(
                                    starter.text,
                                    selecting: NSRange(location: (starter.text as NSString).length, length: 0)
                                )
                            }
                        }
                    }
                    Spacer()
                }
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("Cancel", action: onClose)
                Spacer()
                Button(mode == .snippet ? "Add Snippet" : "Add Clip") {
                    Task { await save() }
                }
                .buttonStyle(.pestoProminent)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!canSave)
            }
        }
        .padding(20)
    }

    @MainActor
    private func save() async {
        guard canSave else { return }
        isSaving = true
        defer { isSaving = false }
        guard await appState.unlockHistoryIfNeeded(), let service = appState.unlockedStorage else {
            errorMessage = HistoryLockedError().localizedDescription
            return
        }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            switch mode {
            case .snippet:
                _ = try await service.addSnippet(text, title: trimmedTitle.isEmpty ? nil : trimmedTitle)
                appState.textEditGeneration += 1
                onClose()
            case .clip:
                let capture = PasteboardCapture.text(text).with(captureMethod: .note)
                let newID = UUID()
                _ = try await service.ingest(
                    capture,
                    preferredItemID: newID,
                    bumpsExistingDuplicate: selectedCollectionID == nil,
                    keepsSameText: true,
                    collectionID: selectedCollectionID
                )
                if !trimmedTitle.isEmpty {
                    let descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == newID })
                    if let item = try? modelContext.fetch(descriptor).first {
                        appState.clipEditor(context: modelContext).edit(item) { editable in
                            editable.customTitle = trimmedTitle
                        }
                    }
                }
                appState.textEditGeneration += 1
                onClose()
            }
        } catch {
            errorMessage = TextEditPolicy.refusal(
                for: error, fallback: String(localized: "Couldn\u{2019}t save the clip.")
            )
        }
    }
}
