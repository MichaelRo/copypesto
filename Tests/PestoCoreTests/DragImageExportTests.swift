// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PestoCore

@Suite("Drag-out EXIF metadata stripping")
struct DragImageExportTests {
    private static func makeJPEGWithGPS() throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(
            data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        let cgImage = try #require(context.makeImage())
        let output = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil))
        let metadata: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 37.3349,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 122.0090,
                kCGImagePropertyGPSLongitudeRef: "W"
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifUserComment: "Secret shooting location"
            ]
        ]
        CGImageDestinationAddImage(dest, cgImage, metadata as CFDictionary)
        #expect(CGImageDestinationFinalize(dest))
        return output as Data
    }

    @Test("stripMetadata false keeps original JPEG bytes and GPS untouched; true removes GPS and EXIF")
    func whenStripMetadataToggled_thenGPSKeptOrRemoved() throws {
        let jpeg = try Self.makeJPEGWithGPS()
        let kept = ImageDownsampler.dragExportPicture(
            from: jpeg, storedUTI: UTType.jpeg.identifier, stripMetadata: false
        )
        #expect(kept.data == jpeg)
        #expect(kept.uti == UTType.jpeg.identifier)

        let stripped = ImageDownsampler.dragExportPicture(
            from: jpeg, storedUTI: UTType.jpeg.identifier, stripMetadata: true
        )
        #expect(stripped.uti == UTType.jpeg.identifier)
        let source = try #require(CGImageSourceCreateWithData(stripped.data as CFData, nil))
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        #expect(props[kCGImagePropertyGPSDictionary] == nil)
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        #expect(exif[kCGImagePropertyExifUserComment] == nil)
    }

    @Test("dragExportFileUTI preserves JPEG, PNG, SVG, PDF, GIF and converts HEIC/TIFF to PNG when stripping")
    func whenPredictingExportUTI_thenMatchesReencodeRules() {
        #expect(ImageDownsampler.dragExportFileUTI(storedUTI: UTType.heic.identifier, stripMetadata: false)
            == UTType.heic.identifier)
        #expect(ImageDownsampler.dragExportFileUTI(storedUTI: UTType.heic.identifier, stripMetadata: true)
            == UTType.png.identifier)
        #expect(ImageDownsampler.dragExportFileUTI(storedUTI: UTType.tiff.identifier, stripMetadata: true)
            == UTType.png.identifier)
        #expect(ImageDownsampler.dragExportFileUTI(storedUTI: UTType.jpeg.identifier, stripMetadata: true)
            == UTType.jpeg.identifier)
        #expect(ImageDownsampler.dragExportFileUTI(storedUTI: UTType.gif.identifier, stripMetadata: true)
            == UTType.gif.identifier)
        #expect(ImageDownsampler.dragExportFileUTI(storedUTI: UTType.pdf.identifier, stripMetadata: true)
            == UTType.pdf.identifier)
    }

    @Test("stripMetadataOnDragOut defaults to false and stays excluded from settings JSON backup")
    func whenCheckingSettingDefaults_thenOffByDefaultAndNotInBackup() {
        #expect(Setting.stripMetadataOnDragOut.defaultValue == false)
        #if os(macOS)
        #expect(!SettingsBackupManager.backupKeys.contains(Setting.stripMetadataOnDragOut.name))
        #endif
    }
}
