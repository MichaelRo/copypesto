// SPDX-License-Identifier: MIT
import PestoCore
import QuickLookThumbnailing
import SwiftUI
import UIKit

/// C8: Tactile File Card with semantic extension micro-badge, fanned multi-file stack, and off-main thumbnail/missing
/// status checks for iOS and iPadOS.
struct FileBody: View {
    let preview: String
    var hasTitle = false
    var isRemote = false
    @State private var thumbnail: UIImage?
    @State private var isMissingLocalFile = false
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    private var urls: [URL] {
        FileClip.urls(from: preview)
    }

    private var firstLocalURL: URL? {
        guard !isRemote else { return nil }
        return urls.first
    }

    private var extensionTag: String? {
        guard urls.count == 1, let ext = urls.first?.pathExtension, !ext.isEmpty else { return nil }
        let upper = ext.uppercased()
        return upper.count <= 5 ? upper : String(upper.prefix(4))
    }

    var body: some View {
        let files = FileClip.summary(of: preview)
        let isMulti = urls.count > 1
        HStack(alignment: .top, spacing: 10) {
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
            } else if isMulti {
                multiFileStackIcon
            } else {
                singleFileBadgeIcon
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(files.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(hasTitle ? 2 : 3)
                if isMulti {
                    ForEach(urls.prefix(2), id: \.self) { url in
                        Text(url.lastPathComponent)
                            .font(.caption)
                            .pestoQuiet()
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    if urls.count > 2 {
                        Text("+\(urls.count - 2) more")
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
        .task(id: firstLocalURL) {
            guard let url = firstLocalURL else {
                thumbnail = nil
                isMissingLocalFile = false
                return
            }
            let exists = await Self.fileExistsOffMain(atPath: url.path)
            isMissingLocalFile = !exists
            guard exists else {
                thumbnail = nil
                return
            }
            let request = QLThumbnailGenerator.Request(
                fileAt: url,
                size: CGSize(width: 44, height: 44),
                scale: displayScale,
                representationTypes: .thumbnail
            )
            thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).uiImage
        }
    }

    private var singleFileBadgeIcon: some View {
        let isDark = colorScheme == .dark
        let tint = extensionTag.map { MobileCardSpecimenPalette.fileExtensionTint(for: $0, dark: isDark) }
            ?? AdaptiveContrast.quiet(contrast)
        return ZStack(alignment: .bottom) {
            Image(systemName: FileClip.symbolName(forText: preview))
                .font(.title)
                .foregroundStyle(AdaptiveContrast.quiet(contrast))
                .padding(.bottom, extensionTag == nil ? 0 : 8)
            if let tag = extensionTag {
                Text(tag)
                    .scaledFont(size: 10, weight: .bold, design: .monospaced, maxScale: 1.05)
                    .foregroundStyle(tint)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(
                        tint.opacity(isDark ? 0.22 : 0.14),
                        in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(tint.opacity(contrast == .increased ? 0.55 : 0.18), lineWidth: 0.5)
                    )
            }
        }
        .frame(width: 40, height: 44)
        .accessibilityHidden(true)
    }

    private var multiFileStackIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14)))
                .frame(width: 30, height: 36)
                .rotationEffect(.degrees(-7))
                .offset(x: -3, y: 1)
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.08))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.18)))
                .frame(width: 30, height: 36)
                .rotationEffect(.degrees(5))
                .offset(x: 3, y: 0)
            Image(systemName: "doc.on.doc.fill")
                .font(.callout)
                .foregroundStyle(AdaptiveContrast.quiet(contrast))
        }
        .frame(width: 40, height: 44)
        .accessibilityHidden(true)
    }

    @concurrent
    private static func fileExistsOffMain(atPath path: String) async -> Bool {
        FileManager.default.fileExists(atPath: path)
    }
}
