// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

/// Focused quick-look preview for a clip on iPhone and iPad, symmetric with Quick Look on macOS.
/// Never displays concealed, secret, or locked content, and offers a direct jump to Edit.
struct ClipPreviewView: View {
    let store: HistoryStore
    let itemID: UUID

    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.pestoSurface) private var ground
    @Environment(\.pestoAccent) private var accent
    @State private var loaded: Loaded?
    @AppStorage(Setting.linkPreviews) private var linkPreviews: Bool

    var body: some View {
        NavigationStack {
            Group {
                if appState.isHistoryLocked {
                    ContentUnavailableView("History Locked", systemImage: "lock")
                } else if let item = store.item(for: itemID), appState.canUseBeforeExpiry(item) {
                    preview(for: item)
                } else {
                    ContentUnavailableView("Clip Deleted", systemImage: "trash")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func preview(for item: ClipboardItem) -> some View {
        let concealment = appState.secretReveal.concealment(for: item)
        let allowed = item.sensitivityRaw == nil && !concealment.isConcealed
        let key = LoadKey(item: item, allowed: allowed, linkPreviews: linkPreviews)
        let current = loaded?.matching(key)
        return Group {
            if !allowed {
                ContentUnavailableView("Clip Hidden", systemImage: "eye.slash")
            } else if item.type == .image {
                ClipThumbnail(
                    itemID: item.id, byteSize: item.byteSize, maxPixel: 2048,
                    accessibilityText: PictureLabel.make(
                        width: item.pixelWidth, height: item.pixelHeight,
                        recognizedText: RecognizedText.hasText(item) ? item.displayPreviewText : nil
                    )
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if item.type == .url, linkPreviews, let linkPicture = current?.picture {
                            Image(uiImage: linkPicture)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 280)
                                .clipShape(.rect(cornerRadius: 12))
                                .accessibilityHidden(true)
                        }
                        ClipBodyView(
                            item: item, content: current?.content, concealment: concealment,
                            revealedText: nil, showsOpenLink: true
                        )
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background(ground.ignoresSafeArea())
        .navigationTitle(item.type.presentation.label)
        .toolbar { toolbar(item, concealment: concealment, content: current?.content) }
        .task(id: key) {
            loaded = nil
            guard allowed, item.type != .image, !appState.isHistoryLockedNow(),
                  let container = appState.historyContainer else { return }
            let isLink = item.type == .url
            let content = await ClipContent.load(itemID: key.id, container: container)
            guard canPublish(key) else { return }
            loaded = Loaded(key: key, content: content)
            if isLink, key.linkPreviews {
                let picture = await CardMedia.linkPicture(for: key.id)
                guard canPublish(key) else { return }
                loaded?.picture = picture
            }
        }
    }

    private func canPublish(_ key: LoadKey) -> Bool {
        guard !Task.isCancelled, !appState.isHistoryLockedNow(),
              let item = store.item(for: key.id), appState.canUseBeforeExpiry(item) else { return false }
        let allowed = item.sensitivityRaw == nil && !appState.secretReveal.concealment(for: item).isConcealed
        return key == LoadKey(item: item, allowed: allowed, linkPreviews: linkPreviews)
    }

    struct LoadKey: Hashable {
        let id: UUID
        let revision: String
        let allowed: Bool
        let linkPreviews: Bool
        let fetched: Bool
        let previewVersion: Int

        init(item: ClipboardItem, allowed: Bool, linkPreviews: Bool) {
            id = item.id
            revision = item.contentHash
            self.allowed = allowed
            self.linkPreviews = linkPreviews
            fetched = item.linkPreviewFetched
            previewVersion = item.linkPreviewVersion
        }
    }

    struct Loaded {
        let key: LoadKey
        let content: ClipContent?
        var picture: UIImage?

        func matching(_ key: LoadKey) -> Self? {
            self.key == key ? self : nil
        }
    }

    @ToolbarContentBuilder
    private func toolbar(
        _ item: ClipboardItem,
        concealment: CardConcealment,
        content: ClipContent?
    )
    -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Done") { library.previewClipID = nil }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Copy", systemImage: "doc.on.doc") {
                Task {
                    if await appState.copyAsync(item) { library.didCopy(item.id) }
                }
            }
            if !concealment.isConcealed, item.sensitivityRaw == nil {
                if item.type == .image, let container = appState.historyContainer {
                    ShareLink(
                        item: DeferredPictureTransfer(
                            itemID: item.id, container: container, isGIF: item.mimeType?.contains("gif") == true
                        ),
                        preview: SharePreview(item.type.presentation.label)
                    )
                } else if let content {
                    ShareLink(item: ClipTransfer(content: content), preview: SharePreview(item.type.presentation.label))
                }
            }
        }
        if #available(iOS 26, *) {
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                library.openFromPreview(item.id)
            } label: {
                Label("Details", systemImage: "info.circle")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(.pestoProminent)
            .tint(accent)
        }
    }
}
