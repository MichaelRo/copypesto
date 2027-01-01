// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import QuickLookThumbnailing
import SwiftUI

/// What a file clip shows on its card: a real QuickLook thumbnail or Pesto's bespoke tactile stationery icon, its
/// name, and where it lives. Pesto keeps only the path, so a remote file or one that moved/was deleted says so.
struct FileCardBody: View {
    let text: String
    /// Whether an animated picture plays (the card is in focus or under the pointer, or auto-play is allowed).
    var animates = false
    var isRemote = false
    var cardDimensions = CGSize(width: 200, height: 180)
    var onMissingCountChanged: ((Int) -> Void)?
    /// A GIF file is read at most this big from disk; its card preview is further bounded to `maxCardAnimatedBytes`.
    private nonisolated static let maxAnimatedBytes = 32 * 1024 * 1024
    private nonisolated static let maxCardAnimatedBytes = 12 * 1024 * 1024
    @State private var animatedPicture: NSImage?
    @State private var thumbnail: NSImage?
    /// Which files are gone and the icon of a local `.app` bundle: both are read off the main thread by `.task`,
    /// never while the card draws, because a file on a stalled network volume would freeze the shelf.
    @State private var missing: [URL] = []
    @State private var appBundleIcon: NSImage?
    @State private var isLocalDirectory = false
    @State private var discards = 0

    private var urls: [URL] {
        FileClip.urls(from: text)
    }

    private var summary: FileClip.Summary {
        FileClip.summary(of: text)
    }

    private var iconSize: FileSpecimenIcon.Size {
        if cardDimensions.width < 175 { return .compact }
        if cardDimensions.width >= 230 { return .large }
        return .regular
    }

    var body: some View {
        Group {
            if let animatedPicture {
                animatedBody(animatedPicture)
            } else {
                plainBody
            }
        }
        // On the wrapper, not on a branch: a task on the branch restarts whenever the branch swaps in, which reset
        // the picture it had just loaded.
        .task(id: "\(isRemote):\(discards):\(text)") { await loadThumbnail() }
        .onDisappear {
            animatedPicture = nil
            thumbnail = nil
            appBundleIcon = nil
            discards &+= 1
        }
    }

    private func animatedBody(_ picture: NSImage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            AnimatedImageView(image: picture, animates: animates)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(summary.title)
                .scaledFont(size: 11, weight: .medium, maxScale: 1.3)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private var plainBody: some View {
        let isNarrow = cardDimensions.width < 175
        let isLarge = cardDimensions.width >= 230
        let dims = iconSize.dimensions
        let maxListedFiles = isLarge ? 3 : 2
        let resolvedURLs = urls
        let resolvedSummary = summary
        return HStack(alignment: .top, spacing: isNarrow ? 7 : (isLarge ? 12 : 10)) {
            iconSpecimen(dims: dims, urls: resolvedURLs)
            VStack(alignment: .leading, spacing: 3) {
                Text(resolvedSummary.title)
                    // Text size capped: fills a fixed-size card.
                        .scaledFont(
                            size: CardTextScale.size(12.5, cardWidth: cardDimensions.width),
                            weight: .semibold,
                            maxScale: 1.25
                        )
                        .lineLimit(2)
                        .truncationMode(.middle)
                if resolvedURLs.count > 1 {
                    VStack(alignment: .leading, spacing: 1.5) {
                        ForEach(Array(resolvedURLs.prefix(maxListedFiles).enumerated()), id: \.offset) { _, url in
                            Text(DisplayTextSanitizer.stripBidiOverrides(url.lastPathComponent))
                                .font(.caption2)
                                .pestoQuiet()
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        if resolvedURLs.count > maxListedFiles {
                            Text("+\(resolvedURLs.count - maxListedFiles) more")
                                .font(.caption2.weight(.medium))
                                .pestoQuiet()
                        }
                    }
                } else if isRemote {
                    Text("On another device")
                        .font(.caption2)
                        .pestoQuiet()
                        .lineLimit(1)
                } else {
                    Text(resolvedSummary.subtitle)
                        .font(.caption2)
                        .pestoQuiet()
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                if !isRemote, !missing.isEmpty {
                    Label(missingLabel(urlCount: resolvedURLs.count), systemImage: "exclamationmark.triangle")
                        .font(.caption2)
                        .foregroundStyle(Color.statusWarning)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func missingLabel(urlCount: Int) -> String {
        guard urlCount > 1 else { return String(localized: "Moved or deleted") }
        return String(localized: "\(missing.count) moved or deleted")
    }

    @ViewBuilder
    private func iconSpecimen(dims: CGSize, urls: [URL]) -> some View {
        if let thumbnail {
            Image(nsImage: thumbnail)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: dims.width, height: dims.height)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                .opacity(!isRemote && !missing.isEmpty ? 0.45 : 1)
        } else if let appBundleIcon {
            Image(nsImage: appBundleIcon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: dims.width, height: dims.height)
                .opacity(!isRemote && !missing.isEmpty ? 0.45 : 1)
        } else {
            FileSpecimenIcon(
                kind: resolvedIconKind(for: urls),
                size: iconSize,
                isDimmed: !isRemote && !missing.isEmpty
            )
        }
    }

    private func resolvedIconKind(for urls: [URL]) -> FileSpecimenIcon.Kind {
        let visual: FileVisualKind = if urls.count == 1, let first = urls.first {
            FileClip.visualKind(for: first, isDirectory: isLocalDirectory || first.hasDirectoryPath)
        } else if urls.count > 1 {
            .stack(count: urls.count)
        } else {
            FileClip.visualKind(forText: text)
        }
        return Self.specimenKind(from: visual)
    }

    static func specimenKind(from visual: FileVisualKind) -> FileSpecimenIcon.Kind {
        switch visual {
        case .folder:
            return .folder
        case let .stack(count):
            return .stack(count: count)
        case let .single(family, label, variant):
            let mappedFamily = FileSpecimenIcon.Family(rawValue: family.rawValue) ?? .generic
            let mappedVariant = FileSpecimenIcon.MotifVariant(rawValue: variant.rawValue) ?? .standard
            return .single(family: mappedFamily, extensionLabel: label, variant: mappedVariant)
        }
    }

    /// Read off the main thread via `BoundedRegularFile` (regular file only, no symlink/FIFO TOCTOU): a file on a
    /// stalled volume must not freeze the shelf.
    private static func loadAnimated(_ url: URL) async -> NSImage? {
        let data = await Task.detached(priority: .utility) { () -> Data? in
            BoundedRegularFile.data(at: url, maxBytes: maxAnimatedBytes)
        }.value
        guard let data,
              let safeGIF = await MediaDecoding.current.boundedAnimatedGIF(
                  from: data, maxBytes: maxCardAnimatedBytes
              ) else
        {
            return nil
        }
        return NSImage(data: safeGIF)
    }

    private func loadThumbnail() async {
        thumbnail = nil
        appBundleIcon = nil
        animatedPicture = nil
        isLocalDirectory = false
        if isRemote {
            missing = []
            onMissingCountChanged?(0)
            return
        }
        let absent = await FileClip.missing(inText: text)
        guard !Task.isCancelled else { return }
        missing = absent
        onMissingCountChanged?(missing.count)
        if missing.isEmpty, let gif = FileClip.animatedPictureURL(inText: text) {
            let animated = await Self.loadAnimated(gif)
            guard !Task.isCancelled else { return }
            animatedPicture = animated
            if animated != nil { return }
        }
        guard urls.count == 1, let url = urls.first, missing.isEmpty else { return }
        if url.pathExtension.lowercased() == "app" {
            let path = url.path
            let tiff = await Task.detached(priority: .utility) {
                NSWorkspace.shared.icon(forFile: path).tiffRepresentation
            }.value
            guard !Task.isCancelled else { return }
            if let tiff { appBundleIcon = NSImage(data: tiff) }
            return
        }
        let isDir = await Task.detached(priority: .utility, operation: { FileClip.isFolder(url) }).value
        guard !Task.isCancelled else { return }
        isLocalDirectory = isDir
        guard !isDir else { return }
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: 48, height: 55), scale: 2, representationTypes: .thumbnail
        )
        if let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request),
           !Task.isCancelled
        {
            thumbnail = NSImage(cgImage: representation.cgImage, size: CGSize(width: 48, height: 55))
        }
    }
}
