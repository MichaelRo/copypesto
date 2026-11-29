// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

struct HoverCardDetail: View {
    let id: UUID
    var collections: [CollectionRef] = []
    var revealedText: String?
    var picture: NSImage?
    var pictureIsAnimated = false
    var link: NSImage?
    var linkIsAnimated = false
    let load: () async -> HoverClip?
    let allowsDisplay: (UUID?) -> Bool
    var copy: (() async -> Bool)?
    var isCurrent: () -> Bool = { true }
    var onScrollsChange: ((Bool) -> Void)?
    var onCopiesTextChange: ((Bool) -> Void)?
    var onUnavailable: (() -> Void)?

    @State private var clip: HoverClip?
    @State private var image: NSImage?
    @State private var highlighted: AttributedString?

    var body: some View {
        Group {
            if let clip {
                CardDetailPopover(
                    clip: clip,
                    collectionName: collections.first { $0.id == clip.collectionID }?.name,
                    revealedText: revealedText, highlighted: highlighted,
                    onScrollsChange: onScrollsChange,
                    onCopyRecognizedText: clip.canCopyRecognizedText ? copy : nil,
                    pictureImage: picture ?? (clip.type == .url ? nil : image),
                    pictureIsAnimated: picture == nil ? clip.mediaIsAnimated : pictureIsAnimated,
                    linkImage: link ?? (clip.type == .url ? image : nil),
                    linkImageIsAnimated: link == nil ? clip.mediaIsAnimated : linkIsAnimated
                )
            } else {
                Color.clear.frame(width: CardDetailPopover.width, height: 1)
                    .accessibilityHidden(true)
            }
        }
        .task(id: id) {
            let loaded = await load()
            guard canUseResult else { return }
            guard let loaded, allowsDisplay(loaded.collectionID) else {
                onUnavailable?()
                return
            }
            if loaded.type == .code, loaded.sensitivity == nil || revealedText != nil {
                let text = DetailPopoverContent.shown(revealedText ?? loaded.text).text
                highlighted = CodeHighlighter.highlight(text, language: loaded.detectedLanguage).attributedString
            } else {
                highlighted = nil
            }
            clip = loaded
            onCopiesTextChange?(loaded.canCopyRecognizedText && copy != nil)
            if let data = loaded.media {
                let decoded = await PreparedImage.image(from: data, animated: loaded.mediaIsAnimated)
                guard canUseResult, allowsDisplay(loaded.collectionID) else { return }
                image = decoded
            }
        }
    }

    private var canUseResult: Bool {
        !Task.isCancelled && isCurrent()
    }
}
