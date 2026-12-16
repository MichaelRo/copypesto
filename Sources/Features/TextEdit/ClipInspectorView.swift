// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

/// The Clip window (ADRs 0071, 0118): one column on the theme's ground, the clip drawn as its card with its title above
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
        let coveredByScreenShare = appState.isContentCovered(screenSharingPrivacy: screenSharingPrivacy)
        let coveredByStrictNSFW = skipSensitiveMedia && item?.isNSFW == true && !isNSFWShown
        Group {
            if coveredByScreenShare || coveredByStrictNSFW {
                // A screen share or Hide Clip Contents covers the whole window, title and details too; a typed draft
                // waits in the model.
                ClipInspectorCover(
                    canReveal: !coveredByScreenShare && coveredByStrictNSFW,
                    reveal: {
                        if let id = item?.id { appState.revealedCoverIDs.insert(id) }
                    },
                    close: { model.close() }
                )
            } else {
                let canToggleNSFW = item.map {
                    $0.isCoveredByContentFilter(in: nsfwMode) || (skipSensitiveMedia && $0.isNSFW)
                } ?? false
                TextEditView(
                    model: model, item: item, editor: editor, collections: pinboards.filter { !$0.isSmart },
                    showsPreview: item.map(showsPreview) ?? false,
                    showsPersonalDetails: item.map(showsPersonalDetails) ?? false,
                    canToggleNSFW: canToggleNSFW,
                    isNSFWShown: isNSFWShown,
                    onToggleNSFW: {
                        guard let id = item?.id else { return }
                        if appState.revealedCoverIDs.contains(id) {
                            appState.revealedCoverIDs.remove(id)
                        } else {
                            appState.revealedCoverIDs.insert(id)
                        }
                    }
                )
            }
        }
        .frame(minWidth: 480, minHeight: 400)
        .background(Color(hex: theme.groundHex(dark: colorScheme == .dark)) ?? .clear)
        // The window is a solid ground in the theme's colour, so the card takes the solid shelf's card fill.
        .environment(\.shelfDrawsGlass, false)
        .environment(\.pestoCardFill, Color(hex: theme.cardHex(dark: colorScheme == .dark)))
    }

    /// The window is a way of showing a clip, so it obeys the card's cover (`CardConcealment`, AGENTS.md): a picture
    /// the content filter blurs, a hidden secret or a clip still being judged shows its facts only.
    private func showsPreview(_ item: ClipboardItem) -> Bool {
        Self.showsPreview(
            of: item, nsfwMode: NSFWMode(rawValue: nsfwModeRaw) ?? .blur,
            nsfwShown: appState.revealedCoverIDs.contains(item.id),
            secretShown: model.isEditable,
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

    /// A hidden secret's title and note stay hidden too, as on its hover card.
    private func showsPersonalDetails(_ item: ClipboardItem) -> Bool {
        item.sensitivity == nil || model.isEditable
    }
}
