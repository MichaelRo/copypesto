// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct ClipCardMenuPreview: View {
    let card: ClipCard
    @State private var playback = CardMediaState()
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isAvailable: Bool {
        !card.item.isDeleted && card.appState.canUseBeforeExpiry(card.item)
    }

    private var playbackKey: CardMediaState.Key? {
        guard !card.appState.isHistoryLocked, isAvailable,
              !card.concealment.isConcealed, card.item.sensitivityRaw == nil,
              !Motion.reduceMotion,
              card.media.isAnimated || card.media.isLinkAnimated || card.item.mimeType?.contains("gif") == true else
        {
            return nil
        }
        return .init(id: card.item.id, isShown: false, byteSize: card.item.byteSize)
    }

    private var previewWidth: CGFloat {
        300
    }

    /// Shows the full picture without cropping when long-pressing an image card, keeping natural proportions within a
    /// comfortable preview height range.
    private var previewFaceAndHeight: (face: CardFace, height: CGFloat?) {
        let base = card.cardFace(width: previewWidth)
        guard case let .picture(_, isAnimated) = base else { return (base, nil) }
        let pixelSize = card.item.pixelSize
        let aspect: CGFloat = if let size = pixelSize, size.width > 0, size.height > 0 {
            size.width / size.height
        } else if let img = card.media.picture?.image, img.size.width > 0, img.size.height > 0 {
            img.size.width / img.size.height
        } else {
            CardGridLayout.aspectRatio
        }
        let footerHeight: CGFloat = card.item.customTitle?.isEmpty == false ? 54 : 34
        let naturalHeight = (previewWidth / max(0.35, aspect)) + footerHeight
        let maxHeight: CGFloat = verticalSizeClass == .compact ? 240 : 380
        let clamped = min(max(naturalHeight, 180), maxHeight)
        return (.picture(.fit, isAnimated: isAnimated), clamped)
    }

    var body: some View {
        let key = playbackKey
        let usesPlayback = key != nil && (playback.picture != nil || playback.linkPicture != nil)
        let layout = previewFaceAndHeight
        Group {
            if card.appState.isHistoryLocked {
                ContentUnavailableView("History Locked", systemImage: "lock")
            } else if isAvailable {
                card.card(
                    face: layout.face,
                    width: previewWidth,
                    height: layout.height,
                    menuMedia: usesPlayback ? playback : nil,
                    isMenuPreview: true
                )
            } else {
                ContentUnavailableView("Clip Deleted", systemImage: "trash")
            }
        }
        .frame(width: previewWidth)
        .task(id: key) {
            guard let key, !card.appState.isHistoryLockedNow(), isAvailable else {
                playback = CardMediaState()
                return
            }
            let container = card.appState.historyContainer
            await playback.load(card.item, container: container, isShown: false, isConcealed: false)
            guard !Task.isCancelled, playbackKey == key else { return }
            await playback.animate(settleDelay: .zero, decode: {
                await CardMedia.gifFrames(
                    itemID: key.id, byteSize: key.byteSize, container: container, budget: .card
                )
            }, linkDecode: {
                await CardMedia.linkGIFFrames(for: key.id, budget: .card)
            })
        }
    }
}
