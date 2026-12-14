// SPDX-License-Identifier: MIT
import UIKit
import XCTest

@MainActor
final class AnimatedCardMenuUITests: MobileUITestCase {
    func test_whenAGIFAppearsInTheGrid_thenItAnimatesImmediately() {
        let app = launch(environment: ["PESTO_UITEST_GIF": "1"], arguments: ["-UITestMotion"])
        let gif = card(containing: "Image", in: app)
        XCTAssertTrue(gif.waitForExistence(timeout: timeout))

        withoutIdleAnimationWait(in: app) {
            XCTAssertEqual(observedColors(), [0, 1], "a GIF card in the main grid animates immediately on appear")
        }
    }

    func test_whenAGIFIsLongPressed_thenItsPreviewShowsBothFrames() {
        let app = launch(environment: ["PESTO_UITEST_GIF": "1"], arguments: ["-UITestMotion"])
        let gif = card(containing: "Image", in: app)
        XCTAssertTrue(gif.waitForExistence(timeout: timeout))

        withoutIdleAnimationWait(in: app) {
            gif.press(forDuration: 1.0)
            XCTAssertTrue(app.buttons["Edit Details"].waitForExistence(timeout: timeout))
            let preview = app.buttons["Preview"].firstMatch
            XCTAssertTrue(preview.waitForExistence(timeout: timeout))
            let menuColors = observedColors()
            capture("animated-menu-preview")
            var previewFrame = preview.frame
            for _ in 0..<20 {
                usleep(50_000)
                let next = preview.frame
                if next == previewFrame, preview.isHittable { break }
                previewFrame = next
            }
            preview.tap()
            XCTAssertEqual(observedColors(), [0, 1], "full Preview plays both frames of the fixture")
            XCTAssertEqual(menuColors, [0, 1], "the long-press preview plays both frames")
        }
    }

    private func observedColors() -> Set<Int> {
        var colors = Set<Int>()
        for _ in 0..<28 {
            colors.formUnion(frameColors(in: XCUIScreen.main.screenshot().image))
            if colors == [0, 1] { break }
            RunLoop.current.run(until: Date.now.addingTimeInterval(0.09))
        }
        return colors
    }

    private func frameColors(in image: UIImage) -> Set<Int> {
        guard let source = image.cgImage else { return [] }
        let side = 120
        var rgba = [UInt8](repeating: 0, count: side * side * 4)
        rgba.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(
                data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        var counts = [0, 0]
        for offset in stride(from: 0, to: rgba.count, by: 4) {
            let (r, g, b) = (rgba[offset], rgba[offset + 1], rgba[offset + 2])
            if r > 240, g < 12, b > 240 { counts[0] += 1 }
            if r < 12, g > 240, b < 12 { counts[1] += 1 }
        }
        return Set(counts.indices.filter { counts[$0] > 80 })
    }
}
