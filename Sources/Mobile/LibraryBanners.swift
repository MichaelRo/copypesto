// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The banner under the content: Undo after a delete, otherwise the last thing done or refused.
struct LibraryBanners: View {
    var messagesOnly = false
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(Setting.dismissedAnnouncementIDs) private var dismissedAnnouncementsRaw: String

    private var hasClips: Bool {
        !(appState.historyStore?.items.isEmpty ?? true)
    }

    var body: some View {
        Group {
            if appState.undoOffer != nil || appState.notice != nil {
                messages
            } else if !messagesOnly, !library.isSearching, hasClips, appState.clipboardOfferCount != nil {
                ClipboardOfferBanner()
            } else if !messagesOnly, !library.isSearching, appState.offersAutoFillTip, !appState.isHistoryLocked {
                AutoFillTipBanner()
            } else if !messagesOnly, !library.isSearching, let count = appState.addCopiesTipCount,
                      !appState.isHistoryLocked
            {
                AddCopiesTipBanner(count: count)
            } else if !messagesOnly, !library.isSearching, let count = appState.clipsAtRiskCount,
                      !appState.hidesSetupEvidence, appState.sync?.isEnabled != true
            {
                ClipsAtRiskBanner(count: count)
            } else if !messagesOnly, !library.isSearching,
                      let announcement = appState.activeAnnouncement(dismissedRaw: dismissedAnnouncementsRaw)
            {
                announcementBanner(announcement)
            }
        }
        .animation(Motion.animation(.pestoMove), value: appState.clipboardOfferCount)
        .animation(Motion.animation(.pestoMove), value: appState.offersAutoFillTip)
        .animation(Motion.animation(.pestoMove), value: appState.addCopiesTipCount)
        .animation(Motion.animation(.pestoMove), value: appState.clipsAtRiskCount)
    }

    private func announcementBanner(_ announcement: AppAnnouncement) -> some View {
        banner {
            Image(systemName: announcement.symbol)
                .accessibilityHidden(true)
            Text(announcement.message)
                .lineLimit(2)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
            Button(announcement.primaryTitle) {
                appState.openAnnouncement(announcement)
            }
            .bold()
            .frame(minWidth: TouchTarget.minimum, minHeight: TouchTarget.minimum)
            .contentShape(.rect)
            .padding(.vertical, -12)
            .accessibilityIdentifier(MobileAccessibilityID.announcementPrimaryButton)
            Button(announcement.secondaryTitle) {
                appState.dismissAnnouncement(announcement)
            }
            .pestoQuiet()
            .frame(minWidth: TouchTarget.minimum, minHeight: TouchTarget.minimum)
            .contentShape(.rect)
            .padding(.vertical, -12)
            .accessibilityIdentifier(MobileAccessibilityID.announcementDismissButton)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(MobileAccessibilityID.announcementBanner)
    }

    private var messages: some View {
        Group {
            // A preview's own copy is said over an Undo from before, which comes back after it.
            if let label = appState.undoOffer, !(messagesOnly && appState.notice != nil) {
                banner {
                    Text(appState.undoOfferNote ?? UndoOfferText.action(label))
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                    Button("Undo") { Task { await appState.undo() } }
                        .bold()
                        .frame(minWidth: TouchTarget.minimum, minHeight: TouchTarget.minimum)
                        .contentShape(.rect)
                        .padding(.vertical, -12)
                        .accessibilityIdentifier(MobileAccessibilityID.undoButton)
                }
            } else if let notice = appState.notice {
                banner {
                    Image(systemName: notice.isProblem ? "exclamationmark.circle" : "checkmark.circle")
                        .accessibilityHidden(true)
                    Text(notice.text)
                    if notice.isProblem, !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                }
                .fixedSize(
                    horizontal: !typeSize.isAccessibilitySize && !notice.isProblem && notice.text.count < 36,
                    vertical: false
                )
                .multilineTextAlignment(.leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(MobileAccessibilityID.noticeBanner)
            }
        }
        .animation(Motion.animation(.pestoMove), value: appState.undoOffer)
        .animation(Motion.animation(.pestoMove), value: appState.notice)
    }

    private func banner(@ViewBuilder _ content: () -> some View) -> some View {
        BannerRow { content() }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .bannerChrome()
            .frame(maxWidth: 560)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// A banner's text and its buttons side by side, or one under the other at accessibility sizes, where a row left the
/// text one word per line (the capsule then becomes a rounded card).
struct BannerRow<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout { content }.font(.subheadline)
    }
}

private struct BannerChrome: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        let isLarge = typeSize.isAccessibilitySize
        content
            .frame(maxWidth: isLarge ? .infinity : nil, alignment: .leading)
            .mobileGlassChrome(in: isLarge ? AnyShape(.rect(cornerRadius: 22)) : AnyShape(.capsule), interactive: true)
    }
}

extension View {
    func bannerChrome() -> some View {
        modifier(BannerChrome())
    }

    /// Once per screen: on each compact tab's stack, and over the whole split view on iPad.
    func libraryBanners() -> some View {
        overlay(alignment: .bottom) { LibraryBanners() }
    }
}
