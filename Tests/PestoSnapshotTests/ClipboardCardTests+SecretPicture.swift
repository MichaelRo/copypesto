// SPDX-License-Identifier: MIT

import SwiftUI
import XCTest
@testable import Pesto
@testable import PestoCore

extension ClipboardCardTests {
    /// ADR 0091: a photo of a card wears the secret cover (lock, mask, picture label) and draws no thumbnail, even
    /// when one is already in the cache from the ingest prewarm.
    func test_sensitiveCard_creditCardPicture() throws {
        let ctx = try makeContext()
        let item = makeItem(
            in: ctx, type: .image, preview: "", sensitivity: .creditCard, maskedPreview: "•••• •••• •••• 4242"
        )
        let red = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor(red: 1, green: 0, blue: 0, alpha: 1).setFill()
            rect.fill()
            return true
        }
        ThumbnailCache.shared.store(.init(image: red, isAnimated: false, byteSize: item.byteSize), for: item.id)
        snapshotCard(ClipboardCard(item: item))
        snapshotCard(ClipboardCard(item: item), named: "light", colorScheme: .light)
    }

    func test_sensitiveCard_creditCardPicture_drawsNoPixelsOfThePicture() throws {
        let ctx = try makeContext()
        let item = makeItem(
            in: ctx, type: .image, preview: "", sensitivity: .creditCard, maskedPreview: "•••• •••• •••• 4242"
        )
        let red = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor(red: 1, green: 0, blue: 0, alpha: 1).setFill()
            rect.fill()
            return true
        }
        ThumbnailCache.shared.store(.init(image: red, isAnimated: false, byteSize: item.byteSize), for: item.id)
        let controller = NSHostingController(rootView: ClipboardCard(item: item)
            .defaultAppStorage(AppDefaults.store)
            .preferredColorScheme(.dark)
            .frame(width: 200, height: 180))
        controller.view.appearance = NSAppearance(named: .darkAqua)
        controller.view.frame = NSRect(x: 0, y: 0, width: 200, height: 180)
        let rep = try XCTUnwrap(controller.view.bitmapImageRepForCachingDisplay(in: controller.view.bounds))
        controller.view.cacheDisplay(in: controller.view.bounds, to: rep)
        for x in stride(from: 4, to: 196, by: 6) {
            for y in stride(from: 4, to: 176, by: 6) {
                let color = try XCTUnwrap(rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                XCTAssertFalse(
                    color.redComponent > 0.9 && color.greenComponent < 0.2 && color.blueComponent < 0.2,
                    "the covered card draws the picture at \(x), \(y)"
                )
            }
        }
    }
}
