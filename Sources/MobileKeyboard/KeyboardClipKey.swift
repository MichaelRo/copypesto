// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

/// One clip on the keyboard: Pesto's card (`QuickInsertCardFace`) with what only the keyboard adds, the feedback
/// after an insert or a copy and the copy mark on a picture.
struct KeyboardClipKey: View {
    enum Feedback: Equatable {
        case inserted
        case copiedImage
        case copiedSmallImage
    }

    let entry: QuickInsertEntry
    let cardSize: CGSize
    let feedback: Feedback?
    var theme: WidgetSnapshot.Theme = .brand
    var appIcon: Data?
    var mediaRevision: UInt64 = 0

    @Environment(\.pestoAccent) private var accent
    @Environment(\.pestoAccentLabel) private var accentLabel
    @State private var loadedPicture: KeyboardThumbnails.Picture?
    @State private var loadedGIF: Data?

    var body: some View {
        let picture = KeyboardThumbnails.shared.cachedPicture(for: entry.id) ?? loadedPicture
        QuickInsertCardFace(
            entry: entry, size: cardSize, theme: theme, appIcon: appIcon,
            picture: picture?.image, backdrop: picture?.backdrop, animatedGIF: loadedGIF
        )
        .task(id: "\(entry.id.uuidString)-\(mediaRevision)") {
            if entry.isAnimated {
                let id = entry.id
                let revision = entry.thumbnailRevision
                let key = KeyboardThumbnails.shared.setKey
                loadedGIF = await Task.detached(priority: .userInitiated) {
                    KeyboardThumbnails.openGIF(id: id, revision: revision, setKey: key)
                }.value
            } else {
                loadedGIF = nil
            }
            guard entry.kind == .image, entry.thumbnailRevision != nil || entry.thumbnail != nil else { return }
            if KeyboardThumbnails.shared.cachedPicture(for: entry.id) != nil { return }
            let thumbnailEntry = entry
            let key = KeyboardThumbnails.shared.setKey
            let data = await Task.detached(priority: .userInitiated) {
                QuickInsertThumbStore.current?.thumbnail(for: thumbnailEntry, key: key) ?? thumbnailEntry.thumbnail
            }.value
            guard let data else { return }
            loadedPicture = await KeyboardThumbnails.shared.loadPicture(for: entry.id, data: data)
        }
        .overlay {
            if feedback != nil {
                QuickInsertCardFace.shape.strokeBorder(accent, lineWidth: 2)
            }
        }
        .overlay(alignment: .topTrailing) {
            if entry.kind == .image, feedback == nil {
                Image(systemName: "doc.on.clipboard")
                    .font(.caption2.weight(.semibold))
                    .padding(5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(6)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .center) {
            if let feedback {
                feedbackBadge(feedback)
            }
        }
        .contentShape(QuickInsertCardFace.shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue(Text(Self.accessibilityValue(of: entry)))
        .accessibilityHint(entry.kind == .image ? Text("Copies this picture") : Text("Inserts this clip"))
        .accessibilityAddTraits(.isButton)
    }

    private func feedbackBadge(_ feedback: Feedback) -> some View {
        let text: LocalizedStringKey = switch feedback {
        case .inserted: "Inserted \u{2713}"
        case .copiedImage: "Copied, paste it"
        case .copiedSmallImage: "Small copy. Open Pesto for the original."
        }
        return Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(accentLabel)
            .lineLimit(3)
            .minimumScaleFactor(0.8)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(accent, in: .rect(cornerRadius: 14, style: .continuous))
            .padding(6)
    }

    private var accessibilityTitle: String {
        if entry.kind == .image {
            return CardPreviewText.spokenExcerpt(
                entry.customTitle ?? entry.recognizedText ?? String(localized: "Picture")
            )
        }
        return CardPreviewText.spokenExcerpt(entry.label())
    }

    private static func accessibilityValue(of entry: QuickInsertEntry) -> String {
        let kind = entry.expandsOnInsert ? String(localized: "Snippet") : entry.kind.presentation.label
        return entry.fromAnotherDevice ? kind + ", " + String(localized: "from another device") : kind
    }
}
