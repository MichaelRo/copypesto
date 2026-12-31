// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

/// The sheets a clip's menu opens over the library: what Decode JWT read and an AI answer. A sheet cannot present over
/// one from below, so the library presents them unless a clip's detail is a sheet over it, and the detail presents
/// them then.
struct ClipResultSheets: ViewModifier {
    enum Host {
        case library
        /// A clip's detail that is itself a sheet (a compact width). On a regular width the detail is the inspector, a
        /// column beside the library, and the library presents.
        case detail(isSheet: Bool)
    }

    let host: Host
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var presents: Bool {
        switch host {
        case .library: !(library.openClipID != nil && sizeClass == .compact)
        case let .detail(isSheet): isSheet
        }
    }

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: jwtBinding) {
                if let result = appState.decodedJWT {
                    JWTDecodeSheet(result: result).presentationDetents([.medium, .large])
                }
            }
            .sheet(isPresented: aiBinding) { AIResultSheet().presentationDetents([.medium, .large]) }
            .alert(
                "Show this clip?",
                isPresented: hardSecretOverrideBinding,
                presenting: appState.pendingHardSecretOverrideID
            ) { id in
                Button("Cancel", role: .cancel) { appState.pendingHardSecretOverrideID = nil }
                Button("Show Anyway", role: .destructive) {
                    Task { await appState.confirmHardSecretOverride(id: id) }
                }
            } message: { _ in
                Text(
                    """
                    Pesto detected a card number, key, token, or password hash in this clip. \
                    Showing it unmasks only this clip on this device. Future copies stay hidden.
                    """
                )
            }
            .alert(
                renamingClipHasTitle ? "Rename" : "Add Title",
                isPresented: renameClipBinding
            ) {
                TextField("Title", text: renameDraftBinding)
                Button("Save") { saveRenamedClip() }
                if renamingClipHasTitle {
                    Button("Remove Title", role: .destructive) { removeRenamedClipTitle() }
                }
                Button("Cancel", role: .cancel) { library.cancelRenaming() }
            }
            .onChange(of: appState.isHistoryLocked) { _, locked in
                if locked { library.cancelRenaming() }
            }
            .onChange(of: appState.secretReveal.isContentCovered) { _, covered in
                if covered { library.cancelRenaming() }
            }
    }

    private var renamingItem: ClipboardItem? {
        guard let id = library.renamingClipID else { return nil }
        return appState.historyStore?.item(for: id)
    }

    private var renamingClipHasTitle: Bool {
        CardTitles.clean(renamingItem?.customTitle) != nil
    }

    private var renameClipBinding: Binding<Bool> {
        Binding(
            get: {
                presents && library.renamingClipID != nil
                    && !appState.isHistoryLocked
                    && !appState.secretReveal.isContentCovered
            },
            set: { if !$0 { library.cancelRenaming() } }
        )
    }

    private var renameDraftBinding: Binding<String> {
        Binding(get: { library.renameDraft }, set: { library.renameDraft = $0 })
    }

    private func admittedRenamingItem() -> (item: ClipboardItem, context: ModelContext)? {
        guard !appState.isHistoryLockedNow(),
              !appState.secretReveal.isContentCovered,
              let item = renamingItem,
              !item.isDeleted,
              appState.canUseBeforeExpiry(item),
              let context = item.modelContext else { return nil }
        let locked = AppDefaults.store.value(for: Setting.lockedCollections)
        let activeCollectionID: UUID? = if case let .collection(cid) = library.filter.scope { cid } else { nil }
        let lock = appState.secretReveal.collectionLock(locked: locked)
        guard lock.admits(collectionID: item.collectionID, in: activeCollectionID) else { return nil }
        return (item, context)
    }

    private func saveRenamedClip() {
        defer { library.cancelRenaming() }
        guard let target = admittedRenamingItem() else { return }
        let cleaned = CardTitles.clean(library.renameDraft)
        guard cleaned != target.item.customTitle else { return }
        let mark = appState.storageService?.undoHistory.recordedCount ?? 0
        appState.clipEditor(context: target.context).edit(target.item) { $0.customTitle = cleaned }
        appState.offerUndo(since: mark)
    }

    private func removeRenamedClipTitle() {
        defer { library.cancelRenaming() }
        guard let target = admittedRenamingItem(), target.item.customTitle != nil else { return }
        let mark = appState.storageService?.undoHistory.recordedCount ?? 0
        appState.clipEditor(context: target.context).edit(target.item) { $0.customTitle = nil }
        appState.offerUndo(since: mark)
    }

    private var hardSecretOverrideBinding: Binding<Bool> {
        Binding(
            get: { presents && appState.pendingHardSecretOverrideID != nil },
            set: { if !$0 { appState.pendingHardSecretOverrideID = nil } }
        )
    }

    private var aiBinding: Binding<Bool> {
        Binding(get: { presents && appState.showsAI }, set: { if !$0 { appState.closeAI() } })
    }

    private var jwtBinding: Binding<Bool> {
        Binding(get: { presents && appState.decodedJWT != nil }, set: { if !$0 { appState.decodedJWT = nil } })
    }
}

extension View {
    func clipResultSheets(_ host: ClipResultSheets.Host) -> some View {
        modifier(ClipResultSheets(host: host))
    }
}
