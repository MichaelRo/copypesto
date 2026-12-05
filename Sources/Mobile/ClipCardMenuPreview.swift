// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct ClipCardMenuPreview: View {
    let card: ClipCard
    @State private var playback = CardMediaState()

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

    var body: some View {
        let key = playbackKey
        let usesPlayback = key != nil && (playback.picture != nil || playback.linkPicture != nil)
        Group {
            if card.appState.isHistoryLocked {
                ContentUnavailableView("History Locked", systemImage: "lock")
            } else if isAvailable {
                card.card(
                    face: card.cardFace(width: 300),
                    width: 300,
                    menuMedia: usesPlayback ? playback : nil,
                    isMenuPreview: key != nil
                )
            } else {
                ContentUnavailableView("Clip Deleted", systemImage: "trash")
            }
        }
        .frame(width: 300)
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
