// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

extension ClipboardCard {
    /// The hover card's content for VoiceOver, which never sees the card. Nothing of a hidden clip but its facts.
    var voiceOverContent: VoiceOverDetails {
        VoiceOverDetails.make(
            for: item,
            collectionName: availableCollections.first { $0.id == item.collectionID }?.name,
            isBlurredAsSensitive: isBlurredAsSensitive,
            isCoveredForPrivacy: isCoveredForPrivacy
        )
    }

    /// Esc, a drag, a context menu or a timeout: the card is gone and does not come back until the pointer leaves.
    func closeDetailForGood() {
        hoverTask?.cancel()
        graceTask?.cancel()
        showDetailPopover = false
        detailSpent = true
    }

    func pointerInsideDetail(_ inside: Bool) {
        pointerInDetail = inside
        if inside {
            graceTask?.cancel()
            detailHeld = true
        } else if !isHovered {
            startDetailGrace()
        }
    }

    func startDetailGrace() {
        graceTask?.cancel()
        detailHeld = true
        graceTask = Task {
            try? await Task.sleep(for: DetailPopoverPolicy.grace)
            guard !Task.isCancelled, !pointerInDetail else { return }
            detailHeld = false
        }
    }

    /// The pointer is on the card or crossing to it: nothing times it out.
    private var isHeldOpen: Bool {
        detailHeld || pointerInDetail
    }

    func restartDetailPopoverTimer() {
        hoverTask?.cancel()
        guard DetailPopoverPolicy.wantsDetail(
            hovered: DetailPopoverPolicy.hoverCounts(hovered: isHovered, pointerMoved: hoverArmed),
            keyboardRevealed: revealsDetail, held: detailHeld,
            suppressed: detailSuppressed || isScrolling || !previewsAllowed || !concealment.allowsHoverDetail,
            spent: detailSpent
        ) else {
            showDetailPopover = false
            return
        }
        hoverTask = Task {
            try? await Task.sleep(for: DetailPopoverPolicy.dwell)
            guard !Task.isCancelled else { return }
            showDetailPopover = true
            guard let delay = DetailPopoverPolicy.autoCloseDelay(hovered: isHovered || isHeldOpen) else { return }
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            closeDetailForGood()
            actions.detailDismissed?()
        }
    }

    /// Copy Recognized Text as a VoiceOver action: on a picture that read some text; the action asks again when run.
    var recognizedTextAction: (() -> Void)? {
        guard item.type == .image, let copy = actions.copyRecognizedText,
              RecognizedText.hasText(item) else { return nil }
        return { _ = copy(item) }
    }

    func detailCard(id: UUID) -> some View {
        let picture = thumbnail
        let presentation = HoverCardHost.shared.presentationID
        let actions = actions
        let link = urlOGImage
        let revealed = revealedSecret
        let showsNSFW = isNSFWRevealed || revealedFromOutside
        return HoverCardDetail(
            id: id, collections: availableCollections, revealedText: revealed?.text,
            picture: picture, pictureIsAnimated: thumbnailIsAnimated,
            link: link, linkIsAnimated: urlOGImageIsAnimated,
            load: { await actions.loadHoverClip?(id, revealed != nil, showsNSFW, picture == nil && link == nil) },
            allowsDisplay: { actions.allowsHoverClip?(id, $0) == true },
            copy: {
                guard HoverCardHost.shared.presentationID == presentation else { return false }
                return await actions.copyHoverText?(id) == true
            },
            isCurrent: { HoverCardHost.shared.presentationID == presentation },
            onScrollsChange: { detailScrolls = $0 },
            onCopiesTextChange: { detailCopiesText = $0 },
            onUnavailable: { closeDetailForGood() }
        )
    }
}
