// SPDX-License-Identifier: MIT
import Foundation

/// Isolates companion-image transcoding behind `Core/Imaging` and `MediaDecoding.current` (ADR 0019) while keeping
/// `Core/Paste` free of direct `Core/Imaging` edges (`CoreDirectoryCycleTests`).
public enum PasteImageCompanions {
    public struct Flavor: Sendable {
        public let typeIdentifier: String
        public let data: Data

        public init(typeIdentifier: String, data: Data) {
            self.typeIdentifier = typeIdentifier
            self.data = data
        }
    }

    public static func needsCompanion(forStoredType typeIdentifier: String) -> Bool {
        switch typeIdentifier {
        case "public.png", "public.tiff", "com.compuserve.gif", "public.gif",
             "public.jpeg", "public.heic", "public.webp", "org.webmproject.webp":
            true
        default:
            false
        }
    }

    /// Synchronous in-process fallback only when `MediaDecoding.current` is in-process; fails closed when an XPC
    /// decoder is installed.
    public static func inProcessFlavors(forStoredType typeIdentifier: String, data: Data) -> [Flavor] {
        guard MediaDecoding.current is InProcessMediaDecodeBackend,
              needsCompanion(forStoredType: typeIdentifier),
              let sanitizedPNG = ImageDownsampler.boundedPNG(from: data, maxPixel: 0) else { return [] }
        return flavors(forStoredType: typeIdentifier, sanitizedPNG: sanitizedPNG)
    }

    /// Decodes via `MediaDecoding.current.boundedPNG` (sandboxed XPC helper on macOS) and derives companion flavours.
    public static func flavorsAsync(forStoredType typeIdentifier: String, data: Data) async -> [Flavor] {
        guard needsCompanion(forStoredType: typeIdentifier),
              let sanitizedPNG = await MediaDecoding.current.boundedPNG(from: data, maxPixel: 0) else { return [] }
        return flavors(forStoredType: typeIdentifier, sanitizedPNG: sanitizedPNG)
    }

    public static func flavors(forStoredType typeIdentifier: String, sanitizedPNG: Data) -> [Flavor] {
        if typeIdentifier == "public.png" {
            guard let tiff = ImageDownsampler.tiffFromSanitizedPNG(sanitizedPNG) else { return [] }
            return [Flavor(typeIdentifier: "public.tiff", data: tiff)]
        }
        guard needsCompanion(forStoredType: typeIdentifier) else { return [] }
        return [Flavor(typeIdentifier: "public.png", data: sanitizedPNG)]
    }
}
