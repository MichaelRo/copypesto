// SPDX-License-Identifier: MIT
import PestoCore
import QuickLookThumbnailing
import SwiftUI
import UIKit

/// C8: Tactile File Card with bespoke Pesto stationery icon family (`FileSpecimenIcon`), archival folders, fanned
/// multi-file stacks, and off-main thumbnail/missing status checks for iOS and iPadOS.
struct FileBody: View {
    let preview: String
    var hasTitle = false
    var isRemote = false
    var isNarrow = false
    @State private var thumbnail: UIImage?
    @State private var isMissingLocalFile = false
    @State private var isLocalDirectory = false
    @Environment(\.displayScale) private var displayScale

    private var urls: [URL] {
        FileClip.urls(from: preview)
    }

    private var firstLocalURL: URL? {
        guard !isRemote else { return nil }
        return urls.first
    }

    private var iconSize: FileSpecimenIcon.Size {
        isNarrow ? .compact : .regular
    }

    private func resolvedIconKind(for urls: [URL]) -> FileSpecimenIcon.Kind {
        let visual: FileVisualKind = if urls.count == 1, let first = urls.first {
            FileClip.visualKind(for: first, isDirectory: isLocalDirectory || first.hasDirectoryPath)
        } else if urls.count > 1 {
            .stack(count: urls.count)
        } else {
            FileClip.visualKind(forText: preview)
        }
        return QuickInsertCardFace.specimenIconKind(from: visual)
    }

    var body: some View {
        let resolvedURLs = urls
        let files = FileClip.summary(of: preview)
        let isMulti = resolvedURLs.count > 1
        let dims = iconSize.dimensions
        HStack(alignment: .top, spacing: isNarrow ? 6 : 10) {
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(width: dims.width, height: dims.height)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
                    )
                    .accessibilityHidden(true)
            } else {
                FileSpecimenIcon(
                    kind: resolvedIconKind(for: resolvedURLs),
                    size: iconSize,
                    isDimmed: !isRemote && isMissingLocalFile
                )
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(files.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(hasTitle ? 2 : 3)
                    .truncationMode(.middle)
                if isMulti {
                    ForEach(resolvedURLs.prefix(2), id: \.self) { url in
                        Text(DisplayTextSanitizer.stripBidiOverrides(url.lastPathComponent))
                            .font(.caption)
                            .pestoQuiet()
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    if resolvedURLs.count > 2 {
                        Text("+\(resolvedURLs.count - 2) more")
                            .font(.caption2.weight(.medium))
                            .pestoQuiet()
                            .lineLimit(1)
                    }
                } else if isRemote {
                    Text("On another device")
                        .font(.caption)
                        .pestoQuiet()
                        .lineLimit(1)
                } else if isMissingLocalFile {
                    Text("Moved or deleted")
                        .font(.caption)
                        .foregroundStyle(Color.statusWarning)
                        .lineLimit(1)
                } else if !files.subtitle.isEmpty {
                    Text(files.subtitle)
                        .font(.caption)
                        .pestoQuiet()
                        .lineLimit(2)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .task(id: firstLocalURL) {
            guard let url = firstLocalURL else {
                thumbnail = nil
                isMissingLocalFile = false
                isLocalDirectory = false
                return
            }
            let (exists, isDir) = await Self.statOffMain(atPath: url.path)
            isMissingLocalFile = !exists
            isLocalDirectory = isDir
            guard exists, !isDir else {
                thumbnail = nil
                return
            }
            let request = QLThumbnailGenerator.Request(
                fileAt: url,
                size: CGSize(width: 44, height: 46),
                scale: displayScale,
                representationTypes: .thumbnail
            )
            thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).uiImage
        }
    }

    @concurrent
    private static func statOffMain(atPath path: String) async -> (exists: Bool, isDirectory: Bool) {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
        return (exists, exists && isDir.boolValue)
    }
}
