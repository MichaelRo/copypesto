// SPDX-License-Identifier: MIT
import Foundation
import Testing

@Suite("Untrusted image decoding stays behind Core/Imaging and the sandboxed helper (ADR 0019)")
struct UntrustedImageDecodeScanTests {
    /// Files outside `Core/Imaging/`, `ImageDecoder/`, and iOS (`Mobile*`) that are audited and allowed to reference
    /// `CGImageSourceCreateWithData` or `NSBitmapImageRep(data:)`. Any new caller must be audited first.
    private static let allowedNonImagingFiles: Set<String> = [
        "AppleIntelligenceClient.swift",
        "BarcodeDetector.swift",
        "OCRService.swift",
        "PerceptualHasher.swift",
        "PictureFingerprint.swift",
        "PreparedImage.swift",
        "SeedFixtures.swift",
        "StorageService+Dedup.swift"
    ]

    private static let patterns = [
        "CGImageSourceCreateWithData(",
        "NSBitmapImageRep(data:",
        "NSBitmapImageRep.init(data:"
    ]

    @Test("no unexpected file outside Core/Imaging, ImageDecoder, and iOS decodes raw image bytes directly")
    func whenScanningSourcesForImageDecoders_thenOnlyAuditedFilesExist() throws {
        let files = try SourceTree.allSwiftFiles(in: SourceTree.minimumFileCounts)
        var unexpected: [String] = []

        for file in files {
            let path = file.path
            if path.contains("/Core/Imaging/") || path.contains("/ExtensionCore/Imaging/")
                || path.contains("/ImageDecoder/")
                || path.contains("/Mobile/") || path.contains("/MobileKeyboard/")
                || path.contains("/MobileShared/")
            {
                continue
            }
            let text = try String(contentsOf: file, encoding: .utf8)
            guard Self.patterns.contains(where: { text.contains($0) }) else { continue }
            if !Self.allowedNonImagingFiles.contains(file.lastPathComponent) {
                unexpected.append(file.lastPathComponent)
            }
        }

        #expect(unexpected.isEmpty, "Unexpected direct image decoding in: \(unexpected)")
    }
}
