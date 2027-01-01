// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// One clip whole, in a sheet on a compact width and in the inspector on a regular one (ADR 0016): its title above it,
/// the clip as its Pesto card with its text typed into in place and its facts at the foot, then its collection, tags
/// and note, all edited where they are shown, with Copy, Share and More in the toolbar.
struct ClipDetailView: View {
    let store: HistoryStore
    let itemID: UUID
    let isSheet: Bool

    @Environment(MobileAppState.self) var appState
    @Environment(LibraryModel.self) var library
    @Environment(\.pestoSurface) private var ground
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]
    @AppStorage(Setting.lockedCollections) private var lockedCollectionsStored: String
    @State private var content: ClipContent?
    @State private var revealedText: String?
    @State private var recognizedText: String?
    @State private var copiedRecognizedText = false
    @State private var copyResetTask: Task<Void, Never>?
    @State var similarIDs: [UUID] = []
    @State var familyProposal: String?
    @State private var loadedID: UUID?
    @State private var showsImagePreview = false
    @State var textIsActive = false
    @State private var editsLongText = false
    @State var textHandle = ClipTextHandle()
    @State var isMakingQuestion = false

    var body: some View {
        NavigationStack {
            Group {
                if let item = store.item(for: itemID), appState.canUseBeforeExpiry(item) {
                    detail(item)
                } else {
                    ContentUnavailableView("Clip Deleted", systemImage: "trash")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .overlay(alignment: .bottom) { if isSheet { LibraryBanners(messagesOnly: true) } }
            .clipResultSheets(.detail(isSheet: isSheet))
            .collectionImportConfirmation(
                active: isSheet && !library.showsSettings && appState.pendingFill == nil
                    && library.snippetEditor == nil && appState.decodedJWT == nil && !appState.showsAI
            )
            .sheet(item: fillBinding) { request in
                SnippetFillSheet(request: request).presentationDetents([.medium, .large])
            }
            .sheet(item: snippetEditorBinding) { target in
                MobileSnippetEditorView(target: target)
            }
            .fullScreenCover(isPresented: $showsImagePreview) {
                ClipPreviewView(
                    store: store,
                    itemID: itemID,
                    onDismiss: { showsImagePreview = false }
                )
            }
        }
        #if DEBUG
        .overlay(alignment: .topTrailing) {
                UITestLayout.swapControl(
                    library: library, actual: sizeClass, identifier: UITestLayout.detailSwapIdentifier
                )
                .padding(.top, 56)
                .padding(.trailing, 16)
            }
        #endif
    }

    private var fillBinding: Binding<SnippetFillRequest?> {
        Binding(
            get: { isSheet && !showsImagePreview ? appState.pendingFill : nil },
            set: { appState.pendingFill = $0 }
        )
    }

    private var snippetEditorBinding: Binding<LibraryModel.SnippetEditorTarget?> {
        Binding(get: { isSheet ? library.snippetEditor : nil }, set: { library.snippetEditor = $0 })
    }

    private func isCollectionAllowed(for item: ClipboardItem) -> Bool {
        let lock = appState.secretReveal.collectionLock(locked: lockedCollectionsStored)
        let activeCollectionID: UUID? = if case let .collection(cid) = library.filter.scope { cid } else { nil }
        return lock.admits(collectionID: item.collectionID, in: activeCollectionID)
    }

    private func detail(_ item: ClipboardItem) -> some View {
        let concealment = appState.secretReveal.concealment(for: item)
        let collectionAllowed = isCollectionAllowed(for: item)
        let coveredForPrivacy = appState.secretReveal.isCoveredForPrivacy(item.id)
        return Group {
            if !collectionAllowed {
                ContentUnavailableView("Collection Locked", systemImage: "lock")
            } else if coveredForPrivacy {
                privacyCover(item)
            } else {
                detailScroll(item, concealment: concealment)
            }
        }
        .background(ground.ignoresSafeArea())
        .accessibilityIdentifier(MobileAccessibilityID.clipDetail)
        .navigationTitle(item.type.presentation.label)
        .toolbar { toolbar(item, concealment: concealment) }
        .onChange(of: collectionAllowed) { _, allowed in
            if !allowed { clearSensitiveDetailState() }
        }
        .onChange(of: coveredForPrivacy) { _, covered in
            if covered { clearSensitiveDetailState() }
        }
        .onChange(of: SecretResetKey(item)) { _, _ in resetShownState(for: item) }
        .task(id: TaskKey(
            id: item.id,
            covered: concealment.isConcealed,
            collectionAllowed: collectionAllowed,
            content: item.contentHash,
            byteSize: item.byteSize,
            analysisPending: item.analysisPending,
            sensitivityRaw: item.sensitivityRaw
        )) {
            await reloadDetail(for: item, concealment: concealment, collectionAllowed: collectionAllowed)
        }
        .onChange(of: appState.secretReveal.isShown(item)) { _, shown in
            if !shown { library.endTextEdit() }
            guard let container = appState.historyContainer else { return }
            let id = item.id
            Task {
                let loaded = await revealed(id, type: item.type, isShown: shown, container: container)
                guard !Task.isCancelled, self.itemID == id, appState.secretReveal.isShownNow(id, in: store) == shown,
                      !appState.secretReveal.isCoveredForPrivacy(id) else
                {
                    return
                }
                revealedText = loaded
            }
        }
        .onChange(of: appState.isHistoryLocked) { _, locked in
            if locked { clearSensitiveDetailState() }
        }
        .onChange(of: itemID) { clearLoadedDetail() }
    }

    private func detailScroll(_ item: ClipboardItem, concealment: CardConcealment) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ClipDetailFields(
                    item: item, collections: collections, isConcealed: concealment.isConcealed,
                    hidesNote: item.sensitivityRaw != nil && !appState.secretReveal.isShown(item)
                ) {
                    VStack(alignment: .leading, spacing: 10) {
                        ClipDetailCard(
                            item: item, isShown: !concealment.isConcealed, isActive: textIsActive,
                            fillsEdges: item.type == .image && !concealment.isConcealed
                        ) {
                            cardContent(item, concealment: concealment)
                        }
                        if item.sensitivityRaw != nil || item.isCoveredByContentFilter(in: NSFWMode.current()),
                           !appState.secretReveal.isCoveredForPrivacy(item.id)
                        {
                            revealControl(item, concealment: concealment)
                        }
                        if !concealment.isConcealed, let recognized = recognizedText, !recognized.isEmpty {
                            recognizedTextCard(recognized, item: item)
                        }
                        snippetAccessory(item, stored: content?.plainText, concealment: concealment)
                    }
                    snippetQuestions(item, stored: content?.plainText, concealment: concealment)
                }
                .id(item.id)
                similarClipsSection(for: item, concealment: concealment)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.peerDeviceNames, appState.peerDeviceNames)
            .environment(\.sourceAppCatalog, appState.sourceApps)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// What the card holds (ADR 0016): the text typed into where it is shown (a snippet's too), a very long one
    /// opened for editing on request, and everything else (a picture, a covered clip) shown as it is.
    @ViewBuilder
    private func cardContent(_ item: ClipboardItem, concealment: CardConcealment) -> some View {
        let text = content?.plainText
        let mode = DetailTextMode.make(canEdit: appState.canEditText(item), text: text)
        switch mode {
        case .inPlace:
            if let text {
                ClipBodyView(
                    item: item, content: content, concealment: concealment, revealedText: revealedText,
                    textEditor: textEditor(item, stored: text)
                )
            }
        case .onRequest:
            if editsLongText || library.textFocusRequest == item.id, let text {
                textEditor(item, stored: text, scrolls: true)
            } else {
                ClipBodyView(item: item, content: content, concealment: concealment, revealedText: revealedText)
                    .accessibilityIdentifier(MobileAccessibilityID.clipDetailBody)
                Button("Edit Text", systemImage: "pencil") { editsLongText = true }
                    .accessibilityIdentifier(MobileAccessibilityID.editTextButton)
            }
        case .readOnly:
            ClipBodyView(
                item: item,
                content: content,
                concealment: concealment,
                revealedText: revealedText,
                onTapImage: item.type == .image && !concealment.isConcealed && item.sensitivityRaw == nil
                    ? { showsImagePreview = true } : nil
            )
            .accessibilityIdentifier(MobileAccessibilityID.clipDetailBody)
        }
    }

    private func clearSensitiveDetailState() {
        showsImagePreview = false
        library.endTextEdit()
        clearLoadedDetail()
    }

    private func clearLoadedDetail() {
        loadedID = nil
        textIsActive = false
        editsLongText = false
        similarIDs = []
        familyProposal = nil
        content = nil
        revealedText = nil
        recognizedText = nil
        copyResetTask?.cancel()
        copyResetTask = nil
        copiedRecognizedText = false
    }

    private func reloadDetail(
        for item: ClipboardItem,
        concealment: CardConcealment,
        collectionAllowed: Bool
    ) async {
        guard !Task.isCancelled, library.openClipID == itemID else { return }
        let id = item.id
        // The same clip saved again (an edit here, a sync) keeps its card until the new text is read, so the editor
        // stays where the person is typing instead of blinking out.
        if loadedID != id { clearLoadedDetail() }
        let revision = item.contentHash
        guard collectionAllowed, !concealment.isConcealed, !appState.isHistoryLockedNow(),
              let container = appState.historyContainer else
        {
            clearSensitiveDetailState()
            return
        }
        library.discardTextEditIfStale(for: id, revision: revision)
        let loaded = item.type == .image ? nil : await ClipContent.load(itemID: id, container: container)
        guard !Task.isCancelled else { return }
        content = loaded
        loadedID = id
        if item.type == .image, let service = appState.storageService {
            let lock = appState.secretReveal.collectionLock(
                locked: AppDefaults.store.value(for: Setting.lockedCollections)
            )
            let activeCollectionID: UUID? = if case let .collection(cid) = library.filter.scope { cid } else { nil }
            let fetchedOCR = try? await service.hoverRecognizedText(
                id: id, collectionLock: lock, scope: activeCollectionID
            )
            guard !Task.isCancelled else { return }
            recognizedText = fetchedOCR
        } else {
            recognizedText = nil
        }
        let shownText = await revealed(
            id, type: item.type, isShown: appState.secretReveal.isShownNow(id, in: store), container: container
        )
        guard !Task.isCancelled else { return }
        revealedText = shownText
        await loadSimilarClips(for: item)
    }

    private func revealed(_ id: UUID, type: ClipboardType, isShown: Bool, container: ModelContainer) async -> String? {
        guard isShown, type != .image else { return nil }
        return await HiddenClipReveal.revealed(
            type: type,
            payload: ClipContent.payload(
                itemID: id, contentHash: appState.secretReveal.shown[id], container: container
            )
        )?.text
    }

    private struct TaskKey: Hashable {
        let id: UUID
        let covered: Bool
        let collectionAllowed: Bool
        let content: String
        let byteSize: Int
        let analysisPending: Bool
        let sensitivityRaw: String?
    }

    @ViewBuilder
    private func revealControl(_ item: ClipboardItem, concealment: CardConcealment) -> some View {
        if item.sensitivityRaw != nil {
            if appState.secretReveal.isShown(item) {
                Button("Hide", systemImage: "eye.slash") {
                    Task { await appState.hideSecret(item.id, savingDraftIn: library) }
                }
            } else if appState.secretReveal.canAuthenticate {
                Button("Show", systemImage: "eye") {
                    Task { await appState.secretReveal.show(item, reason: String(localized: "Show the hidden clip")) }
                }
            } else {
                Text("Set a passcode on this device to show hidden clips. Copy still works.")
                    .font(.footnote)
                    .pestoQuiet()
            }
        } else if item.isCoveredByContentFilter(in: NSFWMode.current()) {
            if !concealment.isNSFWBlurred, appState.secretReveal.isNSFWShown(item.id) {
                Button("Hide", systemImage: "eye.slash") { appState.secretReveal.hideNSFW(item.id) }
            } else {
                Button("Show", systemImage: "eye") {
                    appState.secretReveal.showNSFW(item.id)
                    let id = item.id
                    Task { await appState.storageService?.upgradePendingGIFIfNeeded(id: id) }
                }
            }
        }
    }

    @ViewBuilder
    private func share(_ item: ClipboardItem, concealment: CardConcealment) -> some View {
        if concealment.isConcealed || item.sensitivityRaw != nil {
            EmptyView()
        } else if item.type == .image, let container = appState.historyContainer {
            ShareLink(
                item: DeferredPictureTransfer.make(for: item, container: container, appState: appState),
                preview: SharePreview(item.type.presentation.label)
            )
        } else if let content {
            ShareLink(item: ClipTransfer(content: content), preview: SharePreview(item.type.presentation.label))
        }
    }

    @ToolbarContentBuilder
    private func toolbar(_ item: ClipboardItem, concealment: CardConcealment) -> some ToolbarContent {
        if isSheet {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { library.openClipID = nil }
                    .accessibilityIdentifier(MobileAccessibilityID.clipDetailDone)
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Copy", systemImage: "doc.on.doc") {
                Task {
                    guard await appState.copyAsync(item) else { return }
                    library.didCopy(item.id)
                    Announcer.announce(String(localized: "Copied"))
                }
            }
            .accessibilityIdentifier(MobileAccessibilityID.copyButton)
            share(item, concealment: concealment)
            Menu("More", systemImage: "ellipsis") {
                moreMenuItems(item, concealment: concealment)
            }
        }
    }

    @ViewBuilder
    private func moreMenuItems(_ item: ClipboardItem, concealment: CardConcealment) -> some View {
        if !concealment.isConcealed, item.type == .url,
           case let .openInBrowser(url) = LinkOpenPolicy.action(for: item.displayPreviewText)
        {
            Button("Open Link", systemImage: "safari") { openExternallyIfAllowed(url, for: item) }
        }
        entityActionsMenu(for: item, concealment: concealment)
        if !appState.secretReveal.isCoveredForPrivacy(item.id) {
            Button(item.isPinned ? "Unpin" : "Pin", systemImage: item.isPinned ? "pin.slash" : "pin") {
                let id = item.id
                Task { await appState.togglePin(id) }
            }
        }
        CopyActionsMenu(item: item)
        BarcodeActionsMenu(item: item, isConcealed: concealment.isConcealed)
        AIActionsMenu(item: item)
        if appState.canSetTimedExpiry(of: item), !appState.secretReveal.isCoveredForPrivacy(item.id) {
            ClipExpiryMenu(item: item)
        }
        if CardMenuModel.canMarkSensitive(
            isHiddenSecret: item.sensitivityRaw != nil,
            isCovered: appState.secretReveal.isCoveredForPrivacy(item.id), isPending: item.analysisPending
        ) {
            let covered = item.isCoveredByContentFilter(in: NSFWMode.current())
            Button(
                covered ? "Mark as Not Sensitive" : "Mark as Sensitive",
                systemImage: covered ? "eye" : "eye.slash"
            ) {
                appState.secretReveal.hideNSFW(item.id)
                appState.toggleSensitive(item)
            }
        }
        if !appState.secretReveal.isCoveredForPrivacy(item.id), let choice = SecretChoice.offered(for: item) {
            switch choice {
            case .treatAsSecret:
                Button("Treat as Secret", systemImage: "lock") {
                    Task { await appState.treatAsSecret(item) }
                }
            case .notASecret:
                if appState.secretReveal.canAuthenticate {
                    Button("Not a Secret", systemImage: "lock.open") {
                        Task { await appState.showAsNotSecret(item) }
                    }
                }
            }
        }
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive) {
            let id = item.id
            library.openClipID = nil
            Task { await appState.delete([id]) }
        }
    }
}

private extension ClipDetailView {
    struct SecretResetKey: Equatable {
        let contentHash: String
        let sensitivityRaw: String?
        let isNSFW: Bool
        let isAlwaysCovered: Bool

        init(_ item: ClipboardItem) {
            contentHash = item.contentHash
            sensitivityRaw = item.sensitivityRaw
            isNSFW = item.isNSFW
            isAlwaysCovered = item.isAlwaysCovered
        }
    }

    /// An edit or a sync that changes what a Shown clip holds, or how it is marked, hides it again (ADR 0003).
    func resetShownState(for item: ClipboardItem) {
        appState.secretReveal.hide(item.id)
        if item.isNSFW || item.isAlwaysCovered {
            appState.secretReveal.hideNSFW(item.id)
        }
        if appState.decodedJWT != nil, appState.decodedJWTClipID == item.id {
            appState.decodedJWT = nil
        }
    }

    func privacyCover(_ item: ClipboardItem) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "eye.slash.fill")
                .font(.largeTitle)
                .pestoQuiet()
            Text(CoverFacts(item: item, number: nil, inCollection: false, now: .now).kind)
                .font(.headline)
            Text("Clip contents are covered.")
                .font(.subheadline)
                .pestoQuiet()
            Button("Show") { appState.secretReveal.showUnderCover(item.id) }
                .buttonStyle(.pestoProminent)
                .accessibilityIdentifier(MobileAccessibilityID.showUnderCoverButton)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    @ViewBuilder
    func entityActionsMenu(for item: ClipboardItem, concealment: CardConcealment) -> some View {
        if !concealment.isConcealed, item.sensitivityRaw == nil, !item.analysisPending,
           item.type == .text || item.type == .code
        {
            let entities = Array(EntityDetector.detect(in: item.gridPreview).filter { $0.actionURL != nil }.prefix(4))
            if entities.count == 1, let entity = entities.first, let url = entity.actionURL {
                Button(entity.actionLabel, systemImage: entity.symbolName) {
                    openExternallyIfAllowed(url, for: item)
                }
            } else if entities.count > 1 {
                Menu("Open With", systemImage: "arrow.up.forward.app") {
                    ForEach(Array(entities.enumerated()), id: \.offset) { _, entity in
                        if let url = entity.actionURL {
                            Button(entity.actionLabel, systemImage: entity.symbolName) {
                                openExternallyIfAllowed(url, for: item)
                            }
                        }
                    }
                }
            }
        }
    }

    func openExternallyIfAllowed(_ url: URL, for item: ClipboardItem) {
        guard !appState.isHistoryLockedNow(), appState.canUseBeforeExpiry(item) else { return }
        appState.openExternally(url)
    }

    func recognizedTextCard(_ text: String, item: ClipboardItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text("Text in the picture")
                    .font(.caption.weight(.semibold))
                    .pestoQuiet()
                Spacer(minLength: 0)
                Button(
                    copiedRecognizedText ? "Copied" : "Copy Text",
                    systemImage: copiedRecognizedText ? "checkmark" : "doc.on.doc"
                ) {
                    copyResetTask?.cancel()
                    copyResetTask = Task {
                        if await appState.copyRecognizedText(of: item) {
                            copiedRecognizedText = true
                            try? await Task.sleep(for: .seconds(1.5))
                            guard !Task.isCancelled else { return }
                            copiedRecognizedText = false
                        }
                    }
                }
                .font(.caption.weight(.medium))
            }
            Text(text)
                .font(.callout)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
