// SPDX-License-Identifier: MIT
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import PestoCore
@testable import PestoMobile

/// The keyboard, AutoFill and the widgets draw Pesto's card (ADR 0022): the foot glows in the app's color, the size
/// preview shows as many rows as the keyboard will. Pictures go to `.build/extension-card-renders` for a person to see.
@Suite("Extension cards are the app's cards")
@MainActor
struct ExtensionCardRenderingTests {
    private static let output = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent(".build/extension-card-renders", isDirectory: true)

    private static func entry(color: String?) -> QuickInsertEntry {
        QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "Pick up basil and pine nuts",
            text: "Pick up basil and pine nuts", expandsOnInsert: false, date: .now, source: "Notes",
            sourceBundleID: "com.apple.mobilenotes", sourceColorHex: color
        )
    }

    private func render(_ view: some View, size: CGSize, dark: Bool, name: String) throws -> UIImage {
        let renderer = ImageRenderer(content: view
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.horizontalSizeClass, .compact)
            .environment(\.verticalSizeClass, .regular))
        renderer.scale = 2
        let image = try #require(renderer.uiImage)
        try FileManager.default.createDirectory(at: Self.output, withIntermediateDirectories: true)
        try image.pngData()?.write(to: Self.output.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png"))
        return image
    }

    private struct Pixel {
        let red: Double
        let green: Double
        let blue: Double
        let alpha: Double
    }

    /// The pixel at a point in the rendered picture's own points.
    private func pixel(_ image: UIImage, x: CGFloat, y: CGFloat) throws -> Pixel {
        let cgImage = try #require(image.cgImage)
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let scale = image.scale
        context.draw(cgImage, in: CGRect(
            x: -x * scale, y: -(CGFloat(cgImage.height) - y * scale), width: CGFloat(cgImage.width),
            height: CGFloat(cgImage.height)
        ))
        return Pixel(
            red: Double(bytes[0]) / 255, green: Double(bytes[1]) / 255, blue: Double(bytes[2]) / 255,
            alpha: Double(bytes[3]) / 255
        )
    }

    private func warmth(_ image: UIImage, y: CGFloat) throws -> Double {
        let columns: [CGFloat] = [45, 65, 85, 105, 125, 145]
        let samples = try columns.map { x in
            let sample = try pixel(image, x: x, y: y)
            return sample.red - sample.blue
        }
        return samples.reduce(0, +) / Double(samples.count)
    }

    @Test("a card from a colorful app glows warmer at its foot than at its top; a card without a color stays even")
    func whenTheAppHasAColor_thenTheFootGlows() throws {
        let size = CGSize(width: 180, height: 110)
        for dark in [false, true] {
            let warm = try render(
                QuickInsertCardFace(entry: Self.entry(color: "#F5C400"), size: size, theme: .brand),
                size: size, dark: dark, name: "card-glow"
            )
            let neutral = try render(
                QuickInsertCardFace(entry: Self.entry(color: nil), size: size, theme: .brand),
                size: size, dark: dark, name: "card-neutral"
            )
            let foot = try warmth(warm, y: 105)
            let top = try warmth(warm, y: 5)
            let neutralFoot = try warmth(neutral, y: 105)
            let neutralTop = try warmth(neutral, y: 5)
            #expect(foot - top > neutralFoot - neutralTop + 0.01, "dark: \(dark)")
        }
    }

    @Test("the size preview shows two rows at Medium and Large on an iPhone held upright, one at Small")
    func whenPreviewed_thenRowsFollowTheSize() throws {
        let entries = KeyboardPreviewSamples.entries()
        for (size, rows) in [(KeyboardSize.small, 1), (.system, 2), (.large, 2)] {
            let card = KeyboardLayout.cardSize(size: size, isRegular: false)
            let expected = CGFloat(rows) * card.height + CGFloat(rows - 1) * 6
            let preview = KeyboardSizePreview(size: size, entries: entries, theme: .brand)
            let image = try render(
                preview.fixedSize(horizontal: false, vertical: true),
                size: CGSize(width: 360, height: expected), dark: false, name: "preview-\(size.rawValue)"
            )
            #expect(image.size.height == expected)
            // The row starts at the leading edge: the first card is whole and the gap after it is empty.
            #expect(try pixel(image, x: 3, y: card.height / 2).alpha > 0.9, "\(size)")
            #expect(try pixel(image, x: card.width + 3, y: card.height / 2).alpha < 0.1, "\(size)")
            #expect(KeyboardLayout.rows(size: size, isRegular: false, isLandscape: false) == rows)
        }
    }

    @Test("a widget card of a colorful app glows at its foot")
    func whenWidgetClipHasAColor_thenTheTileGlows() throws {
        let clip = WidgetClip(
            id: UUID(), kind: .text, text: "Pick up basil and pine nuts", source: "Notes", date: .now,
            sourceBundleID: "com.apple.mobilenotes", sourceColorHex: "#F5C400"
        )
        let size = CGSize(width: 160, height: 120)
        let image = try render(
            WidgetCardTile(clip: clip, now: .now, palette: WidgetPalette(theme: .brand, isDark: false)),
            size: size, dark: false, name: "widget-glow"
        )
        let foot = try pixel(image, x: 150, y: 114)
        let top = try pixel(image, x: 150, y: 6)
        #expect(foot.red - foot.blue > top.red - top.blue + 0.01)
    }

    @Test("large keyboard cards fit more text lines than small cards and size preview renders in light and dark")
    func whenLargeKeyboardCardAndPreview_thenFitsMoreLinesAndRenders() throws {
        let smallSize = KeyboardLayout.cardSize(size: .small, isRegular: false)
        let largeSize = KeyboardLayout.cardSize(size: .large, isRegular: false)
        let smallMetrics = CardMetrics(width: smallSize.width, height: smallSize.height, typeSize: .large)
        let largeMetrics = CardMetrics(width: largeSize.width, height: largeSize.height, typeSize: .large)
        #expect(largeMetrics.lines(.callout) > smallMetrics.lines(.callout))

        let entries = KeyboardPreviewSamples.entries()
        for dark in [false, true] {
            let preview = KeyboardSizePreview(
                size: .large,
                entries: entries,
                chipTitles: ["All", "Pinned", "Work"],
                theme: .brand,
                showsKeys: true
            )
            let rendered = try render(preview, size: CGSize(width: 360, height: 320), dark: dark, name: "keys-\(dark)")
            #expect(rendered.size.height == 320)
        }
    }

    @Test("multi-paragraph plain text draws visible ink in both full and compact search extension cards")
    func whenMultiParagraphPlainTextRendered_thenCardDrawsTextPixels() throws {
        let multiParagraph = QuickInsertEntry(
            id: UUID(),
            section: .recent,
            kind: .text,
            title: "First paragraph of the note.\n\nSecond paragraph right below it.",
            text: "First paragraph of the note.\n\nSecond paragraph right below it.",
            expandsOnInsert: false,
            date: .now,
            source: "Notes",
            sourceBundleID: "com.apple.mobilenotes"
        )
        let blank = QuickInsertEntry(
            id: UUID(),
            section: .recent,
            kind: .text,
            title: "",
            text: "",
            expandsOnInsert: false,
            date: .now,
            source: "Notes",
            sourceBundleID: "com.apple.mobilenotes"
        )
        for (label, size) in [("full", CGSize(width: 180, height: 110)), ("compact", CGSize(width: 140, height: 72))] {
            let filled = try render(
                QuickInsertCardFace(entry: multiParagraph, size: size, theme: .brand),
                size: size,
                dark: false,
                name: "multiparagraph-\(label)"
            )
            let empty = try render(
                QuickInsertCardFace(entry: blank, size: size, theme: .brand),
                size: size,
                dark: false,
                name: "multiparagraph-blank-\(label)"
            )
            var differingPixels = 0
            for y in stride(from: CGFloat(14), to: size.height - 22, by: 4) {
                for x in stride(from: CGFloat(12), to: size.width - 12, by: 6) {
                    let a = try pixel(filled, x: x, y: y)
                    let b = try pixel(empty, x: x, y: y)
                    if abs(a.red - b.red) + abs(a.green - b.green) + abs(a.blue - b.blue) > 0.15 {
                        differingPixels += 1
                    }
                }
            }
            #expect(
                differingPixels > 15,
                "\(label) multi-paragraph card rendered blank (\(differingPixels) ink samples)"
            )
        }
    }
}
