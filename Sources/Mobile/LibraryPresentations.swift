// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Everything the library page presents over itself, once for both layouts: Settings, a new note, a new or edited
/// collection, the delete confirmation from the keyboard, and the share sheet a card's menu opens.
struct LibraryPresentations: ViewModifier {
    var presentsSettingsSheet = true
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]

    func body(content: Content) -> some View {
        @Bindable var library = library
        withSyncPresentations(
            content
                .sheet(item: fillBinding) { request in
                    SnippetFillSheet(request: request).presentationDetents([.medium, .large])
                }
                .clipResultSheets(.library)
                .sheet(item: snippetEditorBinding) { target in
                    MobileSnippetEditorView(target: target)
                }
                .sheet(
                    isPresented: settingsSheetBinding,
                    onDismiss: showWelcomeIfAsked,
                    content: { SettingsSheet(usesSidebar: sizeClass == .regular) }
                )
                .sheet(isPresented: $library.showsQuickInsertSetup) { QuickInsertSetupSheet() }
                .sheet(
                    isPresented: $library.isComposing,
                    onDismiss: {
                        library.noteSavesToAll = false
                        library.presentPendingSnippetIfNeeded()
                    },
                    content: { NewNoteView() }
                )
                .sheet(item: $library.sharing) { share in
                    ShareSheet(items: share.items, files: share.files).presentationDetents([.medium, .large])
                }
                .sheet(isPresented: $library.isNamingCollection) {
                    CollectionEditorView(board: nil).presentationDetents([.medium, .large])
                }
                .sheet(item: $library.editingCollection) { board in
                    CollectionEditorView(board: board).presentationDetents([.medium, .large])
                }
                .sheet(
                    item: previewBinding,
                    onDismiss: { library.presentPendingDetailIfNeeded() },
                    content: { target in
                        if let store = appState.historyStore {
                            ClipPreviewView(store: store, itemID: target.id)
                        }
                    }
                )
                .confirmationDialog("Delete this clip?", isPresented: deleteBinding, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) { deletePending() }
                }
                .collectionImportConfirmation(active: canConfirmCollectionImport)
                .fileImporter(
                    isPresented: $library.isImportingCollection,
                    allowedContentTypes: CollectionFileType.importableTypes
                ) { result in
                    if case let .success(url) = result {
                        _ = appState.openCollectionFile(url)
                    }
                }
                .onChange(of: collections.map(\.id)) { _, ids in library.filter.forget(collections: ids) }
        )
    }

    private func withSyncPresentations(_ view: some View) -> some View {
        @Bindable var library = library
        return view
            .sheet(isPresented: approvalBinding) {
                if let sync = appState.sync, let pending = sync.pendingJoin {
                    SyncApproveView(sync: sync, pending: pending)
                }
            }
            .sheet(isPresented: syncFlowBinding) {
                if let sync = appState.sync { SyncFlowSheet(sync: sync) }
            }
            .sheet(isPresented: $library.picksSyncFolder) {
                SyncFolderPicker(
                    initialDirectory: BookmarkedSyncFolder.suggestedPickerDirectory(),
                    onPicked: { url in
                        library.picksSyncFolder = false
                        appState.sync?.useFolder(url)
                    },
                    onCancel: { library.picksSyncFolder = false }
                )
                .ignoresSafeArea()
            }
            .task(id: appState.sync?.isEnabled ?? false) { await watchForJoinRequests() }
            // Settings' root also disappears when a page is pushed over it, so the icon (whose change iOS confirms
            // with an alert) is applied only when Settings itself closes.
            .onChange(of: library.showsSettings) { wasShown, isShown in
                if wasShown, !isShown { MobileAppIcon.applyIfMatching() }
            }
    }

    private var settingsSheetBinding: Binding<Bool> {
        Binding(
            get: { presentsSettingsSheet && library.showsSettings },
            set: { library.showsSettings = $0 }
        )
    }

    private func showWelcomeIfAsked() {
        if appState.takeWelcomeAgainRequest() { appState.showWelcomeAgain() }
    }

    /// Turn On Sync from the welcome opens the same flow as Settings > Sync, over the library. While Settings is up
    /// its own Sync screen presents the flow.
    private var syncFlowBinding: Binding<Bool> {
        Binding(
            get: { appState.sync.map { $0.flow != .idle } == true && !library.showsSettings },
            set: { if !$0 { appState.sync?.cancelFlow() } }
        )
    }

    /// A request from another device appears in the sync folder; the library looks for it while sync is on, as the
    /// Sync screen does while it is open.
    private func watchForJoinRequests() async {
        guard let sync = appState.sync, sync.isEnabled else { return }
        while !Task.isCancelled {
            if !library.showsSettings { sync.refresh() }
            try? await Task.sleep(for: SyncApprovalPresentation.pollInterval)
        }
    }

    private var canConfirmCollectionImport: Bool {
        !anotherSheetIsUp
            && !library.showsQuickInsertSetup
            && !library.isImportingCollection
            && !library.picksSyncFolder
            && (appState.sync?.flow ?? .idle) == .idle
            && appState.sync?.pendingJoin == nil
    }

    private var anotherSheetIsUp: Bool {
        library.showsSettings || library.isComposing || library.snippetEditor != nil || library.isNamingCollection
            || library.editingCollection != nil || library.renamingClipID != nil || library.sharing != nil
            || appState.pendingFill != nil || appState.decodedJWT != nil || appState.showsAI
            || library.previewClipID != nil || library.openClipID != nil && sizeClass == .compact
    }

    private var approvalBinding: Binding<Bool> {
        Binding(
            get: {
                SyncApprovalPresentation.presentsOverLibrary(
                    hasPendingJoin: appState.sync?.pendingJoin != nil, flowIsIdle: appState.sync?.flow == .idle,
                    anotherSheetIsUp: anotherSheetIsUp
                )
            },
            set: { _ in }
        )
    }

    /// A clip's detail sheet and its preview present their own fill sheet, since a sheet cannot present over a sheet
    /// from below.
    private var fillBinding: Binding<SnippetFillRequest?> {
        Binding(
            get: {
                let isCovered = library.previewClipID != nil || library.openClipID != nil && sizeClass == .compact
                return isCovered ? nil : appState.pendingFill
            },
            set: { appState.pendingFill = $0 }
        )
    }

    private var snippetEditorBinding: Binding<LibraryModel.SnippetEditorTarget?> {
        Binding(
            get: { library.openClipID != nil && sizeClass == .compact ? nil : library.snippetEditor },
            set: { library.snippetEditor = $0 }
        )
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { library.pendingDelete != nil }, set: { if !$0 { library.pendingDelete = nil } })
    }

    private var previewBinding: Binding<PreviewTarget?> {
        Binding(
            get: { library.previewClipID.map(PreviewTarget.init) },
            set: { library.previewClipID = $0?.id }
        )
    }

    private func deletePending() {
        guard let id = library.pendingDelete else { return }
        library.pendingDelete = nil
        if library.openClipID == id { library.openClipID = nil }
        if library.previewClipID == id { library.previewClipID = nil }
        Task { await appState.delete([id]) }
    }

    private struct PreviewTarget: Identifiable {
        let id: UUID
    }
}

extension View {
    func libraryPresentations(presentsSettingsSheet: Bool = true) -> some View {
        modifier(LibraryPresentations(presentsSettingsSheet: presentsSettingsSheet))
    }

    func collectionImportConfirmation(active: Bool) -> some View {
        modifier(CollectionImportConfirmation(active: active))
    }
}

private struct CollectionImportConfirmation: ViewModifier {
    let active: Bool
    @Environment(MobileAppState.self) private var appState

    private var presentedImport: MobileAppState.PendingCollectionImport? {
        active ? appState.pendingCollectionImport : nil
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { presentedImport != nil },
            set: { shown in
                if !shown, active {
                    appState.dismissPendingCollectionImport(presentedImport)
                }
            }
        )
    }

    func body(content: Content) -> some View {
        content.confirmationDialog(
            presentedImport.map { CollectionTransferText.importQuestion(name: $0.preview.name) } ?? "",
            isPresented: isPresented,
            titleVisibility: .visible,
            presenting: presentedImport
        ) { pending in
            Button("Import") { appState.acceptPendingCollectionImport(pending) }
            Button("Cancel", role: .cancel) { appState.cancelPendingCollectionImport() }
        } message: { pending in
            Text(CollectionTransferText.importDetail(pending.preview))
        }
    }
}
