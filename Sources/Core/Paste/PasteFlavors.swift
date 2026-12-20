// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit

/// A clip is stored under one pasteboard type, but the app receiving the paste may read only the plain-text one:
/// web fields and Electron apps ignore `public.url` and `public.rtf`.
///
/// Main-actor only: AppKit's RTF and RTFD readers are not thread-safe. Parsed on a background thread while other AppKit
/// work ran, `NSRTFReader` aborted a test process with an Objective-C exception.
@MainActor
public enum PasteFlavors {
    public struct ImageFlavor: Sendable {
        public let type: NSPasteboard.PasteboardType
        public let data: Data

        public init(type: NSPasteboard.PasteboardType, data: Data) {
            self.type = type
            self.data = data
        }
    }

    /// Companion image flavours to write alongside the stored type (PNG and TIFF).
    /// Cocoa editors (Notes, Mail, Pages, Keynote) expect `public.tiff` while Chromium, Electron and Web apps
    /// require `public.png`. Only decodes in-process when `MediaDecoding.current` is in-process; when a sandboxed
    /// XPC decoder is installed, callers use `companionImageFlavorsAsync(forStoredType:data:)` and this fails closed.
    public static func companionImageFlavors(forStoredType typeIdentifier: String, data: Data) -> [ImageFlavor] {
        PasteImageCompanions.inProcessFlavors(forStoredType: typeIdentifier, data: data).map {
            ImageFlavor(type: NSPasteboard.PasteboardType($0.typeIdentifier), data: $0.data)
        }
    }

    /// Produces companion image flavours via `MediaDecoding.current.boundedPNG` so raw untrusted image bytes are
    /// never parsed inside the unsandboxed Mac app (ADR 0019). Fails closed to `[]` if the decoder fails.
    public nonisolated static func companionImageFlavorsAsync(
        forStoredType typeIdentifier: String,
        data: Data
    ) async
    -> [ImageFlavor] {
        await PasteImageCompanions.flavorsAsync(forStoredType: typeIdentifier, data: data).map {
            ImageFlavor(type: NSPasteboard.PasteboardType($0.typeIdentifier), data: $0.data)
        }
    }

    public nonisolated static func needsCompanionImageFlavor(forStoredType typeIdentifier: String) -> Bool {
        PasteImageCompanions.needsCompanion(forStoredType: typeIdentifier)
    }

    /// The plain-text flavour to write next to the stored type; nil when the stored type is already text or is
    /// not textual (images, files).
    public static func plainText(forStoredType typeIdentifier: String, data: Data) -> String? {
        switch NSPasteboard.PasteboardType(typeIdentifier) {
        case .URL:
            String(data: data, encoding: .utf8)
        case .rtf:
            flattened(data, as: .rtf)
        case .rtfd:
            flattened(data, as: .rtfd)
        case .html:
            flattened(data, as: .html)
        default:
            nil
        }
    }

    private static func flattened(_ data: Data, as type: NSAttributedString.DocumentType) -> String? {
        try? NSAttributedString(data: data, options: [.documentType: type], documentAttributes: nil).string
    }
}
#endif
