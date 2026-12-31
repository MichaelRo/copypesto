// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

extension ClipboardCard {
    var concealment: CardConcealment {
        CardConcealment(
            item: item,
            nsfwMode: nsfwMode,
            screenShare: isCoveredForPrivacy,
            nsfwShown: isNSFWRevealed || revealedFromOutside,
            secretShown: revealedSecret != nil || secretRevealedFromOutside
        )
    }

    /// Covered until the verdict: a large text always, a picture while the content filter screens pictures (ADR 0006).
    var waitsForVerdict: Bool {
        CardConcealment.waitsForVerdict(type: item.type, analysisPending: item.analysisPending, nsfwMode: nsfwMode)
    }

    /// A picture waiting for its verdict draws only its placeholder: its pixels are neither decoded for the card nor
    /// shown.
    var pictureWaitsForVerdict: Bool {
        item.type == .image && waitsForVerdict
    }

    /// A picture that holds a secret draws its pixels only after Show: the prewarmed thumbnail in the cache is not
    /// read for it, and none is loaded (ADR 0003).
    var secretPictureStaysCovered: Bool {
        (item.type == .image || item.isSVGSource) && item.sensitivityRaw != nil && revealedSecret != .picture
    }

    /// Covered for a screen share or by hand, until the person shows this card with its Show. Showing it is not
    /// permanent: the cover coming back, or the shelf closing, covers it again.
    var isCoveredForPrivacy: Bool {
        isPrivacyBlurred && !(isNSFWRevealed || revealedFromOutside)
    }

    /// Anything that keeps the card's text from being drawn: a content-filter blur, a secret's mask, or the cover for a
    /// screen share.
    var hidesItsContent: Bool {
        isBlurredAsSensitive || isCoveredForPrivacy || item.sensitivityRaw != nil
    }

    /// Asked while drawing and when opening the card menu: uses `item.byteSize > 0` instead of touching `item.blob`
    /// so scrolling past thousands of text cards never triggers synchronous SwiftData blob faults on `@MainActor`.
    var offersTextEdit: Bool {
        TextEditPolicy.isOffered(
            type: item.type, analysisPending: item.analysisPending, hasBlob: item.byteSize > 0,
            byteSize: item.byteSize, concealment: concealment
        )
    }

    var isBlurredAsSensitive: Bool {
        item.isCoveredByContentFilter(in: nsfwMode) && !(isNSFWRevealed || revealedFromOutside)
    }

    var sensitiveCoverOverlay: some View {
        let onRename: (() -> Void)? = isFocused && offers(.rename) ? { beginRenamingTitle() } : nil
        return CoveredCardFace(
            facts: coverFacts,
            cornerRadius: 12,
            ringColor: isFocused || isSelected || isSuggested ? accent : nil,
            note: String(localized: "Sensitive content"),
            title: personTitle,
            isRenaming: isRenamingTitle,
            onBeginRename: onRename,
            show: performShow,
            titleEditor: { renameOverlay }
        )
    }

    /// A neutral flat ground under the material: over the card's own tint the cover showed an image's or a color's
    /// dominant color (D-02).
    var privacyCoverOverlay: some View {
        CoveredCardFace<EmptyView>(
            facts: coverFacts,
            cornerRadius: 12,
            ringColor: isFocused || isSelected || isSuggested ? accent : nil,
            show: performShow
        )
    }

    var renameField: some View {
        HStack(spacing: 6) {
            TextField("Title", text: $renameText)
                .focused($renameFieldFocused)
                .onAppear {
                    SearchFieldCaret.beginCardTitleRename()
                }
                .onDisappear {
                    SearchFieldCaret.endCardTitleRename()
                }
                // The context menu that started the rename is still closing, and hands the keyboard back to the shelf
                // when it has gone, so the field asks for it a moment later.
                .task {
                    try? await Task.sleep(for: .milliseconds(200))
                    renameFieldFocused = true
                }
                // Text size capped: fills a fixed-size card.
                .scaledFont(size: bodySize(12), weight: .semibold, maxScale: 1.2)
                .textFieldStyle(.plain)
                .onSubmit(commitTitleRename)
                .onChange(of: renameFieldFocused) { wasFocused, nowFocused in
                    if wasFocused, !nowFocused {
                        commitTitleRename()
                    }
                }
                .onChange(of: isFocused) { wasFocused, nowFocused in
                    if wasFocused, !nowFocused {
                        commitTitleRename()
                    }
                }
                .onExitCommand {
                    isRenamingTitle = false
                }
            if !renameText.isEmpty || item.customTitle != nil {
                Button {
                    isRenamingTitle = false
                    edit { $0.customTitle = nil }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .pestoQuiet()
                        .pestoHitTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove Title")
                .help("Remove Title")
            }
        }
    }
}
