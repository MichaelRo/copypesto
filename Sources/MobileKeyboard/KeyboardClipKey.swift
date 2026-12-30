// SPDX-License-Identifier: MIT
import PestoExtensionCore
import PestoMobileUI
import SwiftUI
import UIKit

/// One clip on the keyboard: Pesto's card (`QuickInsertCardFace`) with what only the keyboard adds, the feedback
/// after an insert or a copy and the copy mark on a picture.
struct KeyboardClipKey: View, Equatable {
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
    var thumbnailRevision: UInt64 = 0

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.entry == rhs.entry
            && lhs.cardSize == rhs.cardSize
            && lhs.feedback == rhs.feedback
            && lhs.theme == rhs.theme
            && lhs.appIcon?.count == rhs.appIcon?.count
            && lhs.appIcon.map(AppIconImages.fastFingerprint(of:)) == rhs.appIcon
            .map(AppIconImages.fastFingerprint(of:))
            && lhs.mediaRevision == rhs.mediaRevision
            && lhs.thumbnailRevision == rhs.thumbnailRevision
    }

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
        .equatable()
        .task(id: "\(entry.id.uuidString)-gif-\(mediaRevision)") {
            guard entry.isAnimated else {
                loadedGIF = nil
                return
            }
            let id = entry.id
            let revision = entry.thumbnailRevision
            let key = KeyboardThumbnails.shared.setKey
            #if DEBUG || PESTO_TEST_HOOKS
            let benchRoot = KeyboardThumbnails.shared.benchRoot
            #else
            let benchRoot: URL? = nil
            #endif
            let detached = Task.detached(priority: .userInitiated) {
                guard !Task.isCancelled else { return nil as Data? }
                return KeyboardThumbnails.openGIF(id: id, revision: revision, setKey: key, benchRoot: benchRoot)
            }
            let gifData = await withTaskCancellationHandler {
                await detached.value
            } onCancel: {
                detached.cancel()
            }
            guard !Task.isCancelled else { return }
            loadedGIF = gifData
        }
        .task(id: "\(entry.id.uuidString)-pic-\(mediaRevision)-\(thumbnailRevision)") {
            guard entry.kind == .image, entry.thumbnailRevision != nil || entry.thumbnail != nil else { return }
            if let cached = KeyboardThumbnails.shared.cachedPicture(for: entry.id) {
                loadedPicture = cached
                return
            }
            let pic = await KeyboardThumbnails.shared.loadSidecarPicture(
                for: entry,
                key: KeyboardThumbnails.shared.setKey
            )
            if !Task.isCancelled { loadedPicture = pic }
        }
        .onDisappear {
            loadedGIF = nil
            loadedPicture = nil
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
