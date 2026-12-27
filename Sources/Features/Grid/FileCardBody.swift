// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import QuickLookThumbnailing
import SwiftUI

/// What a file clip shows on its card: the file's icon or a preview of it, its name, and where it lives. Pesto keeps
/// only the path, so a file that has moved or been deleted says so.
struct FileCardBody: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    let text: String
    /// Whether an animated picture plays (the card is in focus or under the pointer, or auto-play is allowed).
    var animates = false
    var cardDimensions = CGSize(width: 200, height: 180)
    /// A GIF file is read at most this big from disk; its card preview is further bounded to `maxCardAnimatedBytes`.
    private nonisolated static let maxAnimatedBytes = 32 * 1024 * 1024
    private nonisolated static let maxCardAnimatedBytes = 12 * 1024 * 1024
    @State private var animatedPicture: NSImage?
    @State private var thumbnail: NSImage?
    /// Which files are gone and the icon of a single file: both are read off the main thread by `.task`, never while
    /// the
    /// card draws, because a file on a stalled network volume would freeze the shelf.
    @State private var missing: [URL] = []
    @State private var fileIcon: NSImage?

    private var urls: [URL] {
        FileClip.urls(from: text)
    }

    private var summary: FileClip.Summary {
        FileClip.summary(of: text)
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
        .task(id: text) { await loadThumbnail() }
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
        let iconWidth: CGFloat = isNarrow ? 36 : (isLarge ? 52 : 46)
        let iconHeight: CGFloat = isNarrow ? 40 : (isLarge ? 56 : 50)
        let maxListedFiles = isLarge ? 3 : 2
        return HStack(alignment: .center, spacing: isNarrow ? 7 : (isLarge ? 12 : 10)) {
            iconSpecimen
                .frame(width: iconWidth, height: iconHeight)
                .opacity(missing.isEmpty ? 1 : 0.4)
            VStack(alignment: .leading, spacing: 3) {
                Text(stemPreservingTitle)
                    // Text size capped: fills a fixed-size card.
                        .scaledFont(
                            size: CardTextScale.size(12.5, cardWidth: cardDimensions.width),
                            weight: .semibold,
                            maxScale: 1.25
                        )
                        .lineLimit(2)
                        .truncationMode(.middle)
                if urls.count > 1 {
                    VStack(alignment: .leading, spacing: 1.5) {
                        ForEach(Array(urls.prefix(maxListedFiles).enumerated()), id: \.offset) { _, url in
                            Text(url.lastPathComponent)
                                .font(.caption2)
                                .pestoQuiet()
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        if urls.count > maxListedFiles {
                            Text("+\(urls.count - maxListedFiles) more")
                                .font(.caption2.weight(.medium))
                                .pestoQuiet()
                        }
                    }
                } else {
                    Text(summary.subtitle)
                        .font(.caption2)
                        .pestoQuiet()
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                if !missing.isEmpty {
                    Label(missingLabel, systemImage: "exclamationmark.triangle")
                        .font(.caption2)
                        .foregroundStyle(Color.statusWarning)
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// Single-file names truncate in the middle of the stem while preserving the extension.
    private var stemPreservingTitle: String {
        summary.title
    }

    private var missingLabel: String {
        guard urls.count > 1 else { return String(localized: "Moved or deleted") }
        return String(localized: "\(missing.count) moved or deleted")
    }

    private var singleExtensionTag: String? {
        guard urls.count == 1, let first = urls.first, !first.hasDirectoryPath else { return nil }
        let ext = first.pathExtension.uppercased()
        return ext.isEmpty || ext.count > 5 ? nil : ext
    }

    private var iconSpecimen: some View {
        ZStack(alignment: .bottom) {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
            } else if urls.count > 1 {
                let fanW: CGFloat = cardDimensions.width < 175 ? 26 : 32
                let fanH: CGFloat = cardDimensions.width < 175 ? 32 : 38
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
                        )
                        .frame(width: fanW, height: fanH)
                        .rotationEffect(.degrees(-7))
                        .offset(x: -4, y: 1)
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.09))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.5)
                        )
                        .frame(width: fanW, height: fanH)
                        .rotationEffect(.degrees(5))
                        .offset(x: 4, y: -1)
                        .overlay {
                            Image(systemName: "doc.on.doc.fill")
                                .font(.system(size: 16))
                                .pestoQuiet()
                        }
                }
            } else if let fileIcon {
                Image(nsImage: fileIcon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(.bottom, singleExtensionTag == nil ? 0 : 6)
            } else {
                Image(systemName: "doc").font(.system(size: 26)).pestoQuiet()
                    .padding(.bottom, singleExtensionTag == nil ? 0 : 6)
            }

            if let ext = singleExtensionTag {
                let tint = CardSpecimenPalette.fileExtensionTint(for: ext, dark: colorScheme == .dark)
                Text(ext)
                    .scaledFont(size: 10, weight: .bold, design: .monospaced, maxScale: 1.05)
                    .foregroundStyle(contrast == .increased ? Color.primary : tint)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(colorScheme == .dark ? Color(white: 0.16) : Color.white)
                            .overlay(
                                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                    .fill(tint.opacity(colorScheme == .dark ? 0.22 : 0.15))
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .strokeBorder(
                                tint.opacity(contrast == .increased ? 0.65 : 0.32),
                                lineWidth: contrast == .increased ? 1 : 0.5
                            )
                    )
                    .offset(y: 4)
            }
        }
    }

    private static func icon(for url: URL, exists: Bool) -> NSImage {
        if exists { return NSWorkspace.shared.icon(forFile: url.path) }
        return NSWorkspace.shared.icon(for: .init(filenameExtension: url.pathExtension) ?? .data)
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
        missing = await FileClip.missing(inText: text)
        animatedPicture = nil
        if missing.isEmpty, let gif = FileClip.animatedPictureURL(inText: text) {
            animatedPicture = await Self.loadAnimated(gif)
            if animatedPicture != nil { return }
        }
        if urls.count == 1, let url = urls.first {
            fileIcon = Self.icon(for: url, exists: missing.isEmpty)
        }
        guard urls.count == 1, let url = urls.first, missing.isEmpty else { return }
        guard await !Task.detached(priority: .utility, operation: { FileClip.isFolder(url) }).value else { return }
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: 44, height: 44), scale: 2, representationTypes: .thumbnail
        )
        if let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
            thumbnail = NSImage(cgImage: representation.cgImage, size: CGSize(width: 44, height: 44))
        }
    }
}
