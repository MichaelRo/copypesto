// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

/// The Clip window (ADR 0016): one column on the theme's ground, the clip drawn as its card with its title above
/// and its properties below, each saved as it is changed and recorded for Undo through `ClipEditor`.
struct ClipInspectorView: View {
    let model: TextEditModel
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Query private var matches: [ClipboardItem]
    @Query(sort: \Pinboard.sortOrder) private var pinboards: [Pinboard]
    @AppStorage(Setting.screenSharingPrivacy) private var screenSharingPrivacy: Bool
    @AppStorage(Setting.nsfwMode) private var nsfwModeRaw: String
    @AppStorage(Setting.skipSensitiveMedia) private var skipSensitiveMedia: Bool
    @AppStorage(Setting.appTheme) private var themeRaw: String
    @AppStorage(Setting.appThemeDark) private var darkThemeRaw: String
    @Environment(\.colorScheme) private var colorScheme
    @State private var isAuthenticatingSecret = false

    private var theme: AppTheme {
        AppTheme.resolve(light: themeRaw, dark: darkThemeRaw, isDark: colorScheme == .dark)
    }

    init(model: TextEditModel) {
        self.model = model
        let id = model.clipID
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        _matches = Query(descriptor)
    }

    var body: some View {
        let item = matches.first.flatMap { $0.isDeleted ? nil : $0 }
        let editor = appState.clipEditor(context: modelContext)
        let nsfwMode = NSFWMode(rawValue: nsfwModeRaw) ?? .blur
        let isNSFWShown = item.map { appState.revealedCoverIDs.contains($0.id) } ?? false
        let isSecretShown = item.map { appState.revealedSecretIDs.contains($0.id) } ?? false
        let coveredByScreenShare = appState.isContentCovered(screenSharingPrivacy: screenSharingPrivacy)
        let coveredByStrictNSFW = skipSensitiveMedia && item?.isNSFW == true && !isNSFWShown
        Group {
            if coveredByScreenShare || coveredByStrictNSFW {
                // A screen share or Hide Clip Contents covers the whole window, title and details too; a typed draft
                // waits in the model.
                ClipInspectorCover(
                    canReveal: !coveredByScreenShare && coveredByStrictNSFW,
                    reveal: {
                        if let id = item?.id {
                            appState.revealedCoverIDs.insert(id)
                            Task { await appState.storageService?.upgradePendingGIFIfNeeded(id: id) }
                        }
                    },
                    close: { model.close() }
                )
            } else {
                let canToggleNSFW = item.map {
                    $0.isCoveredByContentFilter(in: nsfwMode) || (skipSensitiveMedia && $0.isNSFW)
                } ?? false
                let canToggleSecret = item?.sensitivityRaw != nil && appState.authenticationAvailability == .available
                TextEditView(
                    model: model, item: item, editor: editor, collections: pinboards.filter { !$0.isSmart },
                    showsPreview: item.map { showsPreview($0, secretShown: isSecretShown) } ?? false,
                    showsPersonalDetails: item.map { showsPersonalDetails($0, secretShown: isSecretShown) } ?? false,
                    canToggleNSFW: canToggleNSFW,
                    isNSFWShown: isNSFWShown,
                    onToggleNSFW: {
                        guard let id = item?.id else { return }
                        if appState.revealedCoverIDs.contains(id) {
                            appState.revealedCoverIDs.remove(id)
                        } else {
                            appState.revealedCoverIDs.insert(id)
                            Task { await appState.storageService?.upgradePendingGIFIfNeeded(id: id) }
                        }
                    },
                    canToggleSecret: canToggleSecret,
                    isSecretShown: isSecretShown,
                    onToggleSecret: {
                        guard let item else { return }
                        Task { await toggleSecret(for: item) }
                    }
                )
            }
        }
        .onChange(of: coveredByScreenShare) { _, covered in
            guard covered, let item else { return }
            appState.revealedSecretIDs.remove(item.id)
            appState.revealedCoverIDs.remove(item.id)
            if item.sensitivityRaw != nil {
                Task { await model.conceal() }
            }
        }
        .onChange(of: isSecretShown) { _, shown in
            guard let item, item.sensitivityRaw != nil else { return }
            let nsfwAllowed = !item.isCoveredByContentFilter(in: nsfwMode) || isNSFWShown
            Task { await syncSecretState(for: item, shown: shown && nsfwAllowed) }
        }
        .onChange(of: isNSFWShown) { _, shown in
            guard let item, item.isCoveredByContentFilter(in: nsfwMode) else { return }
            let secretAllowed = item.sensitivityRaw == nil || isSecretShown
            Task { await syncSecretState(for: item, shown: shown && secretAllowed) }
        }
        .frame(minWidth: 480, minHeight: 400)
        .background(Color(hex: theme.groundHex(dark: colorScheme == .dark)) ?? .clear)
        // The window is a solid ground in the theme's colour, so the card takes the solid shelf's card fill.
        .environment(\.shelfDrawsGlass, false)
        .environment(\.pestoCardFill, Color(hex: theme.cardHex(dark: colorScheme == .dark)))
    }

    /// The window is a way of showing a clip, so it obeys the card's cover (`CardConcealment`, AGENTS.md): a picture
    /// the content filter blurs, a hidden secret or a clip still being judged shows its facts only.
    private func showsPreview(_ item: ClipboardItem, secretShown: Bool) -> Bool {
        Self.showsPreview(
            of: item, nsfwMode: NSFWMode(rawValue: nsfwModeRaw) ?? .blur,
            nsfwShown: appState.revealedCoverIDs.contains(item.id),
            secretShown: secretShown,
            readsPictureText: StorageService.readsImages(in: RuntimeConfiguration.current)
        )
    }

    static func showsPreview(
        of item: ClipboardItem, nsfwMode: NSFWMode, nsfwShown: Bool = false, secretShown: Bool,
        readsPictureText: Bool
    )
    -> Bool {
        CardConcealment(
            screenShareBlur: false,
            nsfwBlurred: item.isCoveredByContentFilter(in: nsfwMode) && !nsfwShown,
            maskedSecret: item.sensitivity != nil, secretShown: secretShown,
            pendingAnalysis: CardConcealment.waitsForVerdict(
                type: item.type, analysisPending: item.analysisPending, nsfwMode: nsfwMode,
                readsPictureText: readsPictureText
            )
        ).allowsHoverDetail
    }

    /// A hidden secret's title and note stay hidden until shown, as on its hover card.
    private func showsPersonalDetails(_ item: ClipboardItem, secretShown: Bool) -> Bool {
        item.sensitivity == nil || secretShown
    }

    private func toggleSecret(for item: ClipboardItem) async {
        guard !isAuthenticatingSecret else { return }
        if appState.revealedSecretIDs.contains(item.id) {
            if model.isEditable, model.hasUnsavedChanges {
                await model.saveIfChanged()
            }
            appState.revealedSecretIDs.remove(item.id)
            return
        }
        isAuthenticatingSecret = true
        defer { isAuthenticatingSecret = false }
        guard await appState.authenticateInShelf(
            reason: String(localized: "Show a clip that is hidden"), inShelf: false
        ) else { return }
        guard !item.isDeleted, !appState.isHistoryLockedNow(),
              !appState.isContentCovered(screenSharingPrivacy: screenSharingPrivacy) else { return }
        appState.revealedSecretIDs.insert(item.id)
    }

    private func syncSecretState(for item: ClipboardItem, shown: Bool) async {
        if shown {
            guard !model.isEditable else { return }
            let editable = TextEditOutcome.isEditable(type: item.type, analysisPending: item.analysisPending)
                && item.byteSize <= TextEditPolicy.maxEditableBytes
            guard editable, let text = item.blob?.decryptedText() else { return }
            model.load(
                clipID: item.id, text: text, revision: item.contentHash,
                isMonospaced: item.type == .code || item.type == .color, isEditable: true,
                focusesText: false, isPinned: item.isPinned
            )
        } else if model.isEditable {
            await model.conceal()
        }
    }
}
