// SPDX-License-Identifier: MIT
import LinkPresentation
import PestoCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Presents an exported file (`.pesto` collection, `.pestobackup`, `.json`) with clean title and icon metadata in the
/// iOS share sheet so messaging apps render a document tile instead of raw bytes.
/// Thread-safety: `url` and `title` are immutable; `cachedShareCard` is guarded by `cacheLock`.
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

    private let cacheLock = NSLock()
    private var cachedShareCard: UIImage?

    func activityViewControllerLinkMetadata(_: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = title
        metadata.originalURL = url
        metadata.url = url
        if let icon = UIImage(named: "WelcomeJar") {
            metadata.iconProvider = NSItemProvider(object: icon)
            if url.pathExtension.lowercased() == CollectionFileType.fileExtension {
                let card = cacheLock.withLock {
                    if let cached = cachedShareCard { return cached }
                    let rendered = Self.collectionShareCard(title: title, icon: icon)
                    cachedShareCard = rendered
                    return rendered
                }
                metadata.imageProvider = NSItemProvider(object: card)
            }
        }
        return metadata
    }

    /// Renders a clean branded card for `.pesto` collection files so messaging apps show a rich Pesto preview tile.
    private static func collectionShareCard(title: String, icon: UIImage) -> UIImage {
        let size = CGSize(width: 600, height: 314)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            let colors = [
                UIColor(red: 0.243, green: 0.569, blue: 0.376, alpha: 1).cgColor,
                UIColor(red: 0.122, green: 0.353, blue: 0.212, alpha: 1).cgColor
            ]
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1]
            ) {
                context.cgContext.drawLinearGradient(
                    gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: []
                )
            }
            let iconRect = CGRect(x: 48, y: (size.height - 120) / 2, width: 120, height: 120)
            icon.draw(in: iconRect)
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            style.alignment = .natural
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 34, weight: .bold),
                .foregroundColor: UIColor.white,
                .paragraphStyle: style
            ]
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .medium),
                .foregroundColor: UIColor.white.withAlphaComponent(0.84),
                .paragraphStyle: style
            ]
            let cleanTitle = (title as NSString).deletingPathExtension
            (cleanTitle as NSString).draw(
                with: CGRect(x: 196, y: 102, width: size.width - 236, height: 44),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                attributes: titleAttrs,
                context: nil
            )
            (String(localized: "Pesto Collection") as NSString).draw(
                with: CGRect(x: 196, y: 158, width: size.width - 236, height: 32),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                attributes: subAttrs,
                context: nil
            )
        }
    }
}

/// Immutable share-sheet payload (`String`, `URL`, `UIImage`, or `FileActivityItemSource`) built once on a worker
/// task by `prepare(_:)` and handed off read-only to `@MainActor` UIKit presentation.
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
