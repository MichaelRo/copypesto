// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import PestoCore
@testable import PestoMobile

@Suite("What the keyboard copies for every kind of picture")
@MainActor
struct KeyboardCopiesEveryPictureTests {
    struct Kind: CustomTestStringConvertible {
        let type: UTType
        let copied: UTType
        let frames: Int
        var isClear = false

        var testDescription: String {
            "\(type.identifier), \(frames) frames\(isClear ? ", clear" : "")"
        }
    }

    private nonisolated static let kinds = [
        Kind(type: .jpeg, copied: .jpeg, frames: 1),
        Kind(type: .png, copied: .png, frames: 1),
        Kind(type: .png, copied: .png, frames: 1, isClear: true),
        Kind(type: .heic, copied: .jpeg, frames: 1),
        Kind(type: .tiff, copied: .jpeg, frames: 1),
        Kind(type: .gif, copied: .gif, frames: 12),
        Kind(type: .gif, copied: .gif, frames: 1)
    ]

    @Test("a picture keeps its size, its frames and its clear parts", arguments: kinds)
    func whenCopied_thenItIsTheWholePicture(kind: Kind) async throws {
        let size = CGSize(width: 900, height: 600)
        let original = try Self.picture(kind, size: size)

        let (item, _) = try await copy(original, as: kind.type)

        let copied = try #require(item[kind.copied.identifier])
        let source = try #require(CGImageSourceCreateWithData(copied as CFData, nil))
        #expect(CGImageSourceGetCount(source) == kind.frames)
        #expect(try #require(ImageDownsampler.pixelDimensions(of: copied)) == (900, 600))
        if kind.type == .gif { #expect(copied == original, "every byte, so its timing too") }
        if kind.isClear {
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo))
        }
    }

    @Test("a GIF too large to keep is said to be a small copy, never passed off as the GIF")
    func whenTheGIFIsTooLarge_thenThereIsNoWholeOne() async throws {
        var gif = try Self.picture(Kind(type: .gif, copied: .gif, frames: 3), size: CGSize(width: 200, height: 100))
        gif.append(Data(count: QuickInsertGIFStore.maxGIFBytes))

        let (_, isWhole) = try await copy(gif, as: .gif)

        #expect(!isWhole)
    }

    private func copy(_ data: Data, as type: UTType) async throws -> (item: [String: Data], isWhole: Bool) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-copies-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = try await MobileTestLibrary()
        let target = QuickInsertTarget(
            file: QuickInsertFile(root: root), keys: QuickInsertKeyStore(secrets: InMemorySecretStore()),
            isEnabled: { true }, isKeyboardAdded: { true }, options: { .init() }
        )
        #expect(await library.state.add(ClipCapture.picture(data, typeIdentifier: type.identifier)))
        let clip = try await library.settle()
        library.state.quickInsert = target
        await library.state.writeQuickInsertAsync()
        await library.state.quickInsertPicturesSettled()

        let key = try #require(try target.keys.key())
        let entry = try #require(try target.file.read(with: key).entries.first { $0.id == clip.id })
        let whole = entry.wholePicture(gifs: target.gifs, pictures: target.pictures, key: key)
        let small = target.thumbs.thumbnail(for: entry, key: key)
        return try (KeyboardPicturePaste.item(for: #require(whole ?? small)), whole != nil)
    }

    private static func picture(_ kind: Kind, size: CGSize) throws -> Data {
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            output, kind.type.identifier as CFString, kind.frames, nil
        ))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = !kind.isClear
        for frame in 0..<kind.frames {
            let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor(hue: CGFloat(frame) / 12, saturation: 0.8, brightness: 0.8, alpha: 1).setFill()
                context.fill(CGRect(x: 40, y: 40, width: size.width / 2, height: size.height / 2))
            }
            try CGImageDestinationAddImage(destination, #require(image.cgImage), [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.08]
            ] as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }
}
