// SPDX-License-Identifier: MIT
import PestoCore
import QuickLookThumbnailing
import SwiftUI
import UIKit

struct FileBody: View {
    let preview: String
    var hasTitle = false
    var isRemote = false
    @State private var thumbnail: UIImage?
    @State private var isMissingLocalFile = false
    @Environment(\.displayScale) private var displayScale

    private var firstLocalURL: URL? {
        guard !isRemote else { return nil }
        return FileClip.urls(from: preview).first
    }

    var body: some View {
        let files = FileClip.summary(of: preview)
        HStack(alignment: .top, spacing: 10) {
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
            } else {
                Image(systemName: FileClip.symbolName(forText: preview))
                    .font(.title)
                    .pestoQuiet()
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(files.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(hasTitle ? 2 : 3)
                if isRemote {
                    Text("On another device")
                        .font(.caption)
                        .pestoQuiet()
                        .lineLimit(1)
                } else if isMissingLocalFile {
                    Text("Moved or deleted")
                        .font(.caption)
                        .pestoQuiet()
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

    @concurrent
    private static func fileExistsOffMain(atPath path: String) async -> Bool {
        FileManager.default.fileExists(atPath: path)
    }
}
