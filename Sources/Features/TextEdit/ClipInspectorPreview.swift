// SPDX-License-Identifier: MIT
import AppKit
import os
import PestoCore
import QuickLookThumbnailing
import SwiftData
import SwiftUI

/// The Clip window's content for a clip it does not edit (ADR 0016): a picture as large as the pane allows, a file
/// as its Quick Look preview (several as a list), and anything else as its hover card. The caller decides whether
/// the clip may be shown at all (`CardConcealment`).
struct ClipInspectorPreview: View {
    let item: ClipboardItem
    @State private var picture: NSImage?
    @State private var pictureIsAnimated = false
    @State private var recognizedText: String?
    @State private var recognizedTextHeight: CGFloat = 0
    @State private var copiedRecognizedText = false
    @State private var copyResetTask: Task<Void, Never>?
    @State private var fileThumbnail: NSImage?
    @State private var missing: [URL] = []
    /// Read when the view is made, not on every draw: a file clip's paths are its sealed text.
    @State private var fileURLs: [URL]
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState

    /// Twice the pane's width on a Retina display; the full-resolution bitmap is never decoded.
    static let pictureMaxPixel = 1024
    private static let fileThumbnailSide: CGFloat = 320
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "ClipInspectorPreview")

    init(item: ClipboardItem, picture: NSImage? = nil, pictureIsAnimated: Bool = false, fileThumbnail: NSImage? = nil) {
        self.item = item
        let cached = ThumbnailCache.shared.entry(for: item.id, byteSize: item.byteSize)
        _picture = State(initialValue: picture ?? cached?.image)
        _pictureIsAnimated = State(initialValue: picture == nil ? cached?.isAnimated ?? false : pictureIsAnimated)
        _fileThumbnail = State(initialValue: fileThumbnail)
        _fileURLs = State(
            initialValue: item.type == .file ? (ClipText.full(of: item).map(FileClip.urls(from:)) ?? []) : []
        )
    }

    var body: some View {
        switch item.type {
        case .image:
            pictureBody
                .task(id: PictureTaskKey(
                    id: item.id,
                    byteSize: item.byteSize,
                    analysisPending: item.analysisPending,
                    sensitivityRaw: item.sensitivityRaw,
                    contentHash: item.contentHash
                )) {
                    await loadPicture()
                }
                .onChange(of: item.id) {
                    copyResetTask?.cancel()
                    copyResetTask = nil
                    copiedRecognizedText = false
                    recognizedTextHeight = 0
                }
                .onDisappear {
                    copyResetTask?.cancel()
                    copyResetTask = nil
                }
        case .file:
            fileBody
                .task(id: item.id) { await loadFiles() }
        default:
            let id = item.id
            ScrollView {
                HoverCardDetail(
                    id: id,
                    load: { await loadDetail(id: id) },
                    allowsDisplay: { collectionID in
                        !appState.isHistoryLockedNow() &&
                            appState.collectionLock.admits(
                                collectionID: collectionID,
                                in: appState.selectedCollectionID
                            )
                    }
                )
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func loadDetail(id: UUID) async -> HoverClip? {
        guard let service = appState.unlockedStorage else { return nil }
        do {
            return try await service.hoverClip(
                id: id,
                collectionLock: appState.collectionLock,
                scope: appState.selectedCollectionID,
                secretShown: appState.revealedSecretIDs.contains(id),
                showsNSFW: appState.revealedCoverIDs.contains(id)
            )
        } catch {
            Self.logger.error("Reading clip details failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private var pictureBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if let picture {
                    if pictureIsAnimated {
                        AnimatedImageView(
                            image: picture, animates: !Motion.reduceMotion,
                            contentMode: .scaleProportionallyUpOrDown, aspectFit: true
                        )
                    } else {
                        Image(nsImage: picture)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Picture")

            if let text = recognizedText, !text.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: 8) {
                        Text("Text in the picture")
                            .font(.caption.weight(.semibold))
                            .pestoQuiet()
                        Spacer(minLength: 0)
                        Button(
                            copiedRecognizedText ? "Copied" : "Copy Text",
                            systemImage: copiedRecognizedText ? "checkmark" : "doc.on.doc"
                        ) {
                            appState.copyRecognizedText(of: item)
                            copiedRecognizedText = true
                            copyResetTask?.cancel()
                            copyResetTask = Task {
                                try? await Task.sleep(for: .seconds(1.5))
                                guard !Task.isCancelled else { return }
                                copiedRecognizedText = false
                            }
                        }
                        .buttonStyle(.pestoLink)
                        .font(.caption)
                    }
                    ScrollView(.vertical) {
                        Text(text)
                            .font(.callout)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { height in
                                recognizedTextHeight = height
                            })
                    }
                    .frame(height: recognizedTextHeight > 0 ? min(recognizedTextHeight, 110) : nil)
                    .frame(maxHeight: 110)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier(AccessibilityID.clipInspectorPreview)
    }

    @ViewBuilder
    private var fileBody: some View {
        let urls = fileURLs
        VStack(spacing: 12) {
            if urls.count == 1, let url = urls.first {
                Group {
                    if let fileThumbnail {
                        Image(nsImage: fileThumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: Self.fileThumbnailSide, maxHeight: Self.fileThumbnailSide)
                    } else {
                        FileSpecimenIcon(
                            kind: FileCardBody.specimenKind(from: FileClip.visualKind(for: url)),
                            size: .large,
                            isDimmed: missing.contains(url)
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
                fileRow(url)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(urls, id: \.self) { fileRow($0) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.clipInspectorPreview)
    }

    private func fileRow(_ url: URL) -> some View {
        HStack(spacing: 10) {
            FileSpecimenIcon(
                kind: FileCardBody.specimenKind(from: FileClip.visualKind(for: url)),
                size: .compact,
                isDimmed: missing.contains(url)
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: DisplayTextSanitizer.stripBidiOverrides(url.lastPathComponent))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: DisplayTextSanitizer.stripBidiOverrides(url.deletingLastPathComponent().path))
                    .pestoCaption()
                    .lineLimit(1)
                    .truncationMode(.head)
                if missing.contains(url) {
                    Text("Moved or deleted").pestoCaption()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .accessibilityElement(children: .combine)
    }

    private struct PictureTaskKey: Hashable {
        let id: UUID
        let byteSize: Int
        let analysisPending: Bool
        let sensitivityRaw: String?
        let contentHash: String
    }

    private func loadPicture() async {
        let id = item.id
        if item.sensitivityRaw == nil, let service = appState.unlockedStorage {
            recognizedText = try? await service.hoverRecognizedText(
                id: id, collectionLock: appState.collectionLock, scope: appState.selectedCollectionID
            )
        } else {
            recognizedText = nil
        }
        let service = await ThumbnailServices.shared.service(for: modelContext.container)
        guard !Task.isCancelled else { return }
        let loaded = await PictureLoadRetry.load(
            mayRetry: { !appState.isHistoryLockedNow() },
            attempt: { await Self.decodedPicture(for: id, from: service) }
        )
        guard let loaded, !Task.isCancelled else { return }
        picture = loaded.image
        pictureIsAnimated = loaded.isAnimated
    }

    private static func decodedPicture(
        for id: UUID, from service: ThumbnailService
    ) async
    -> (image: NSImage, isAnimated: Bool)? {
        guard let result = await service.thumbnail(for: id, maxPixel: pictureMaxPixel),
              let image = await PreparedImage.image(from: result.data, animated: result.isAnimated) else { return nil }
        return (image, result.isAnimated)
    }

    /// Read off the main thread: a file on a stalled volume must not freeze the window.
    private func loadFiles() async {
        guard let text = ClipText.full(of: item) else { return }
        let urls = FileClip.urls(from: text)
        missing = await FileClip.missing(inText: text)
        guard urls.count == 1, let url = urls.first, missing.isEmpty else { return }
        guard await !Task.detached(priority: .utility, operation: { FileClip.isFolder(url) }).value else { return }
        let side = Self.fileThumbnailSide
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: side, height: side), scale: 2, representationTypes: .thumbnail
        )
        guard let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request),
              !Task.isCancelled else { return }
        fileThumbnail = NSImage(cgImage: representation.cgImage, size: representation.contentRect.size)
    }
}
