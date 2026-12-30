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
        let kept = try #require(ImageDownsampler.dragExportPicture(
            from: jpeg, storedUTI: UTType.jpeg.identifier, stripMetadata: false
        ))
        #expect(kept.data == jpeg)
        #expect(kept.uti == UTType.jpeg.identifier)

        let stripped = try #require(ImageDownsampler.dragExportPicture(
            from: jpeg, storedUTI: "PUBLIC.JPEG", stripMetadata: true
        ))
        #expect(stripped.uti == UTType.jpeg.identifier)
        let source = try #require(CGImageSourceCreateWithData(stripped.data as CFData, nil))
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        #expect(props[kCGImagePropertyGPSDictionary] == nil)
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        #expect(exif[kCGImagePropertyExifUserComment] == nil)
    }

    @Test("stripMetadata fails closed on corrupt bytes instead of leaking original data")
    func whenStripMetadataCannotDecode_thenFailsClosed() {
        let garbage = Data("not-an-image-with-gps".utf8)
        let result = ImageDownsampler.dragExportPicture(
            from: garbage, storedUTI: UTType.jpeg.identifier, stripMetadata: true
        )
        #expect(result == nil)
    }

    @Test("TIFF with GPS strips metadata and converts cleanly to PNG matching dragExportFileUTI")
    func whenStrippingTIFF_thenExportsCleanPNG() throws {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(
            data: nil, width: 12, height: 12, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.4, green: 0.2, blue: 0.7, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 12, height: 12))
        let cgImage = try #require(context.makeImage())
        let tiff = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(tiff, UTType.tiff.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cgImage, [
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 32.0, kCGImagePropertyGPSLatitudeRef: "N"]
        ] as CFDictionary)
        #expect(CGImageDestinationFinalize(dest))

        let exported = try #require(ImageDownsampler.dragExportPicture(
            from: tiff as Data, storedUTI: UTType.tiff.identifier, stripMetadata: true
        ))
        #expect(exported.uti == UTType.png.identifier)
        #expect(exported.uti == ImageDownsampler.dragExportFileUTI(
            storedUTI: UTType.tiff.identifier,
            stripMetadata: true
        ))
        let source = try #require(CGImageSourceCreateWithData(exported.data as CFData, nil))
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        #expect(props[kCGImagePropertyGPSDictionary] == nil)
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
