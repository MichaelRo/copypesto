// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

/// The root SwiftUI view rendered inside `OverlayPanel`.
/// It hosts the glass shelf background, the CommandBar at top and the horizontal card GridView.
struct OverlayRootView: View {
    @Environment(AppState.self) var appState: AppState
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var glow = ShelfGlow()
    @State private var showsAnnouncementQRCode = false
    @AppStorage(Setting.accentColorHex) private var accentColorHex: String
    @AppStorage(Setting.appTheme) private var appThemeRaw: String
    @AppStorage(Setting.appThemeDark) private var appThemeDarkRaw: String
    @AppStorage(Setting.dismissedAnnouncementIDs) private var dismissedAnnouncementsRaw: String
    @AppStorage(Setting.screenSharingPrivacy) private var screenSharingPrivacy: Bool

    private var axPermissionBanner: some View {
        Button {
            AccessibilityPermission.turnOn()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.statusWarning)
                    .accessibilityHidden(true)
                Text("Accessibility access needed for auto-paste — click to fix")
                    .scaledFont(size: 11)
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 10))
                    .pestoQuiet()
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(bannerFill(.orange))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(AccessibilityID.accessibilityBanner)
    }

    /// At the default contrast a 10%-opacity tint is enough to read as a banner; under
    /// Increase Contrast it also gets a solid border, since low-opacity fills are exactly what that
    /// setting asks views to stop relying on alone.
    private func bannerFill(_ tint: Color) -> some View {
        ZStack {
            // A ground of its own under the tint: on bare glass the message read from 3:1 to 5:1 over the wallpaper
            // (the audit failed the Undo banner's text in light mode).
            Color.opaqueSurface
            tint.opacity(0.10)
            if contrast == .increased {
                Rectangle().strokeBorder(tint.opacity(0.6), lineWidth: 1)
            }
        }
    }

    private func userErrorBanner(_ message: String) -> some View {
        Button { appState.dismissUserError() } label: {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.octagon.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.statusBad)
                    .accessibilityHidden(true)
                Text(message)
                    .scaledFont(size: 11)
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "xmark")
                    .font(.system(size: 10))
                    .pestoQuiet()
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 3)
            .background(bannerFill(.red))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering { appState.holdUserError() } else { appState.releaseUserError() }
        }
        .accessibilityIdentifier(AccessibilityID.userErrorBanner)
    }

    /// A capsule in the band under the cards (where the selection bar floats), so a delete never covers a card's
    /// header.
    private func undoBanner(_ label: UndoLabel) -> some View {
        ShelfBannerCapsule(
            symbol: "arrow.uturn.backward.circle.fill",
            message: UndoText.action(label),
            primary: .init(title: "Undo (\u{2318}Z)", identifier: AccessibilityID.undoButton) {
                appState.performUndo()
            },
            onDismiss: { appState.dismissUndoOffer() }
        )
        .fixedSize()
        .onHover { hovering in
            if hovering { appState.holdUndoOffer() } else { appState.releaseUndoOffer() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.undoBanner)
    }

    /// A share can end without a sign the detector sees, so the covered shelf says why and how to get the clips back.
    private var shareCoverBanner: some View {
        ShelfBannerCapsule(
            symbol: "eye.slash",
            message: String(localized: "Your screen may be shared, so clip contents are hidden."),
            primary: .init(title: "Show Clip Contents", identifier: AccessibilityID.shareCoverShowButton) {
                appState.showClipContents()
            }
        )
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.shareCoverBanner)
    }

    private var clickHint: some View {
        Text("Return or a double-click pastes.")
            .scaledFont(size: 11)
            .pestoQuiet()
            .padding(.horizontal, 12)
            .frame(height: 24)
            .background(Capsule().fill(Color.opaqueSurface))
            .allowsHitTesting(false)
            .onAppear { appState.noteClickHintDrawn() }
            .accessibilityIdentifier(AccessibilityID.clickHint)
    }

    private func storageBanner(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.statusWarning)
                .accessibilityHidden(true)
            Text(message)
                .scaledFont(size: 11)
                .foregroundStyle(.primary)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(bannerFill(.orange))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(AccessibilityID.storageBanner)
    }

    /// One app starts its import; several are chosen from in Settings.
    private func importOfferButtonTitle(_ sources: [ImportSource]) -> LocalizedStringKey {
        if sources.count == 1 { return "Import\u{2026}" }
        return "Choose\u{2026}"
    }

    private func importOfferText(_ sources: [ImportSource]) -> String {
        let names = ImportOfferPolicy.bannerNames(for: sources)
        let parts = names.more > 0 ? names.shown + [String(localized: "\(names.more) more")] : names.shown
        return String(localized: "You have \(CountText.list(parts)). Bring your history into Pesto?")
    }

    private func excludedCopyBanner(_ notice: ExcludedCopyNotice) -> some View {
        ShelfBannerCapsule(
            symbol: "hand.raised",
            message: String(localized: "Last copy skipped while \(notice.appName) was in front."),
            primary: .init(
                title: "Keep This Clip",
                identifier: AccessibilityID.excludedCopyKeepButton
            ) {
                Task { await appState.keepExcludedCopyAction?(notice) }
            },
            secondary: .init(
                title: "Dismiss",
                identifier: AccessibilityID.excludedCopyDismissButton
            ) {
                appState.dismissExcludedCopyNotice()
            }
        )
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.excludedCopyBanner)
    }

    private func announcementBanner(_ announcement: AppAnnouncement) -> some View {
        ShelfBannerCapsule(
            symbol: announcement.symbol,
            message: announcement.message,
            primary: .init(
                title: LocalizedStringKey(announcement.primaryTitle),
                identifier: AccessibilityID.announcementPrimaryButton
            ) {
                if announcement.showsQRCode {
                    showsAnnouncementQRCode = true
                } else {
                    appState.openAnnouncement(announcement)
                }
            },
            secondary: .init(
                title: LocalizedStringKey(announcement.secondaryTitle),
                identifier: AccessibilityID.announcementDismissButton
            ) {
                appState.dismissAnnouncement(announcement)
            }
        )
        .fixedSize()
        .popover(isPresented: $showsAnnouncementQRCode, arrowEdge: .bottom) {
            if let url = AnnouncementPolicy.safeActionURL(for: announcement) {
                AnnouncementQRPopover(url: url) {
                    showsAnnouncementQRCode = false
                    appState.openAnnouncement(announcement)
                } done: {
                    showsAnnouncementQRCode = false
                    appState.dismissAnnouncement(announcement)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.announcementBanner)
    }

    private func importOfferBanner(_ sources: [ImportSource]) -> some View {
        ShelfBannerCapsule(
            symbol: "tray.and.arrow.down",
            message: importOfferText(sources),
            primary: .init(
                title: importOfferButtonTitle(sources), identifier: AccessibilityID.importOfferImportButton
            ) { appState.answerImportOffer(accepted: true) },
            secondary: .init(title: "Not Now", identifier: AccessibilityID.importOfferDismissButton) {
                appState.answerImportOffer(accepted: false)
            }
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.importOfferBanner)
    }

    var body: some View {
        ZStack {
            // swiftlint:disable:next redundant_discardable_let
            let _ = RenderProbe.hit("OverlayRootView")
            VStack(spacing: 0) {
                // Everything above the row (the banners, then the command bar) is measured, and what passes the
                // command bar's budget (`ShelfHeight.commandBlock`) grows the panel (`AppState.shelfTopOverflow`): a
                // banner, or the command bar at a large system text size, once pushed the row and the Undo offer under
                // it
                // past the lower edge.
                VStack(spacing: 0) {
                    if let notice = StorageNotice.message(
                        hasStorage: appState.historyContainer != nil,
                        isOnDisk: appState.storeIsOnDisk,
                        isOutOfSpace: appState.storeFailedOutOfSpace
                    ) {
                        storageBanner(notice)
                    }

                    if appState.asksForAccessibilityInShelf {
                        axPermissionBanner
                    }

                    if !appState.importOffer.isEmpty {
                        importOfferBanner(appState.importOffer)
                    }

                    CommandBarView()
                        .commandBarLocked(appState.isHistoryLocked)
                        .padding(.horizontal, 16)
                        .padding(.top, ShelfHeight.commandTopInset)
                        .padding(.bottom, ShelfHeight.commandBottomInset)
                }
                .zIndex(2)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    appState.shelfTopOverflow = ShelfHeight.topOverflow(
                        measuredHeight: height, isSearchActive: appState.isSearchActive
                    )
                }

                BiometricLockOverlay {
                    GridView(
                        onFocusChanged: { [glow] dominantColor, _ in glow.focusChanged(to: dominantColor) }
                    )
                }
                // The error banner that comes and goes sits in the room above the cards (where a focused card lifts),
                // so
                // showing it does not move the toolbar and the cards under the pointer (D-03). The banners that stay
                // (storage, Accessibility, an import offer) keep their place in the layout above. The Undo offer is a
                // capsule under the cards and covers none of them.
                .overlay(alignment: .bottom) { bottomCapsule }
                .animation(Motion.animation(.pestoQuick), value: appState.isClickHintVisible)
                .overlay(alignment: .top) {
                    VStack(spacing: 0) {
                        if let message = appState.lastUserError { userErrorBanner(message) }
                    }
                    // Up into the padding the toolbar leaves under its chips, so a 28 point banner stays below the
                    // command bar without crowding cards.
                    .offset(y: -8)
                }
            }
            .background(ShelfBackground(glow: glow))
        }
        .ignoresSafeArea()
        // The panel is not exposed to accessibility as a window, so the root view carries the identifier.
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Clipboard history")
        .accessibilityIdentifier(AccessibilityID.overlayPanel)
        .shelfSurfaceEnvironment()
        .pestoAccented(stored: accentColorHex, theme: appThemeRaw, darkTheme: appThemeDarkRaw)
        // Thread the synced SwiftData container so @Query in GridView has a ModelContext.
        .modelContainerIfAvailable(appState.historyContainer)
    }

    @ViewBuilder
    private var bottomCapsule: some View {
        let inset = ShelfHeight.bottomCapsuleInset()
        let announcement = appState.activeAnnouncement(dismissedRaw: dismissedAnnouncementsRaw)
        let excludedNotice = appState.activeExcludedCopyNotice()
        let slot = ShelfBottomSlot.choose(.init(
            offersUndo: appState.undoOffer != nil, hasExcludedCopy: excludedNotice != nil,
            hasSuggestion: appState.shelfSuggestion != nil,
            hasAnnouncement: announcement != nil, showsClickHint: appState.isClickHintVisible,
            offersImport: !appState.importOffer.isEmpty, isShelfVisible: appState.isOverlayVisible,
            isPaused: appState.isCapturingPaused,
            isLocked: appState.isHistoryLocked,
            isCovered: appState.isContentCovered(
                screenSharingPrivacy: screenSharingPrivacy
            ),
            isCoveredByShare: appState.isScreenBeingShared && screenSharingPrivacy,
            isSelectionBarVisible: appState.isSelectionBarVisible
        ))
        switch slot {
        case .undo:
            if let label = appState.undoOffer {
                undoBanner(label)
                    .padding(.leading, appState.isSelectionBarVisible ? 16 : 0)
                    .frame(maxWidth: .infinity, alignment: appState.isSelectionBarVisible ? .leading : .center)
                    .padding(.bottom, inset)
                    .transition(.opacity.combined(with: .offset(y: 8)))
            }
        case .shareCover:
            shareCoverBanner
                .padding(.horizontal, 16)
                .padding(.bottom, inset)
                .transition(.opacity)
        case .excludedCopy:
            if let excludedNotice {
                excludedCopyBanner(excludedNotice)
                    .padding(.horizontal, 16)
                    .padding(.bottom, inset)
                    .transition(.opacity)
            }
        case .suggestion:
            if let presentation = appState.shelfSuggestion {
                SuggestionBanner(presentation: presentation)
                    .padding(.horizontal, 16)
                    .padding(.bottom, inset)
            }
        case .announcement:
            if let announcement {
                announcementBanner(announcement)
                    .padding(.horizontal, 16)
                    .padding(.bottom, inset)
                    .transition(.opacity)
            }
        case .clickHint:
            clickHint
                .padding(.bottom, inset)
                .transition(.opacity)
        case nil:
            EmptyView()
        }
    }
}

// MARK: - Conditional model container injection

private extension View {
    @ViewBuilder
    func modelContainerIfAvailable(_ container: ModelContainer?) -> some View {
        if let container {
            self.modelContainer(container)
        } else {
            self
        }
    }
}
