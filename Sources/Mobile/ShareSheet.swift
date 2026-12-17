// SPDX-License-Identifier: MIT
import LinkPresentation
import PestoCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Presents an exported file (`.pesto` collection, `.pestobackup`, `.json`) with clean title and icon metadata in the
/// iOS share sheet so messaging apps render a document tile instead of raw bytes.
final class FileActivityItemSource: NSObject, UIActivityItemSource, @unchecked Sendable {
    let url: URL
    let title: String

    init(url: URL, title: String? = nil) {
        self.url = url
        self.title = title ?? url.lastPathComponent
    }

    func activityViewControllerPlaceholderItem(_: UIActivityViewController) -> Any {
        url
    }

    func activityViewController(_: UIActivityViewController, itemForActivityType _: UIActivity.ActivityType?) -> Any? {
        url
    }

    func activityViewController(
        _: UIActivityViewController,
        dataTypeIdentifierForActivityType _: UIActivity.ActivityType?
    )
        -> String
    {
        if url.pathExtension.lowercased() == CollectionFileType.fileExtension {
            return CollectionFileType.identifier
        }
        return UTType(filenameExtension: url.pathExtension)?.identifier ?? UTType.data.identifier
    }

    func activityViewControllerLinkMetadata(_: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = title
        metadata.originalURL = url
        metadata.url = url
        if let icon = UIImage(named: "WelcomeJar") {
            metadata.iconProvider = NSItemProvider(object: icon)
        }
        return metadata
    }
}

struct ClipShare: Identifiable, @unchecked Sendable {
    static let maxSharePixels = InboxPolicy.maxConvertedPixel * InboxPolicy.maxConvertedPixel

    let id = UUID()
    let items: [Any]

    /// The files made for this share, removed when the share sheet is done.
    var files: [URL] {
        items.compactMap { item -> URL? in
            if let url = item as? URL { return url }
            if let source = item as? FileActivityItemSource { return source.url }
            return nil
        }.filter { ShareFile.owns($0) }
    }

    init(_ content: ClipContent) {
        items = switch content {
        case let .text(text): [text]
        case let .link(url, _): [url]
        case let .picture(data, type): Self.pictureItems(data, typeIdentifier: type)
        }
    }

    init(file: URL, title: String? = nil) {
        items = [FileActivityItemSource(url: file, title: title)]
    }

    static func prepare(_ content: ClipContent) async -> ClipShare {
        switch content {
        case .text, .link:
            ClipShare(content)
        case .picture:
            await Task.detached(priority: .userInitiated) {
                ClipShare(content)
            }.value
        }
    }

    /// A GIF or PDF goes out as a file of its own (`UIImage` drops GIF animation and cannot represent a PDF); any other
    /// picture goes as a pixel-bounded image.
    static func pictureItems(_ data: Data, typeIdentifier: String) -> [Any] {
        if typeIdentifier == UTType.pdf.identifier,
           let file = try? ShareFile.write(data, fileExtension: "pdf")
        {
            return [file]
        }
        if typeIdentifier == UTType.gif.identifier || data.isGIF,
           let file = try? ShareFile.write(data, fileExtension: "gif")
        {
            return [file]
        }
        if let dims = ImageDownsampler.pixelDimensions(of: data) {
            let (pixels, overflow) = dims.width.multipliedReportingOverflow(by: dims.height)
            if !overflow, pixels <= Self.maxSharePixels, let image = UIImage(data: data) {
                return [image]
            }
        }
        if let png = ImageDownsampler.thumbnailPNG(from: data, maxPixel: InboxPolicy.maxConvertedPixel),
           let image = UIImage(data: png)
        {
            return [image]
        }
        return [data]
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    var files: [URL] = []

    func makeUIViewController(context _: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in files.forEach(ShareFile.remove) }
        return controller
    }

    func updateUIViewController(_: UIActivityViewController, context _: Context) {}
}
