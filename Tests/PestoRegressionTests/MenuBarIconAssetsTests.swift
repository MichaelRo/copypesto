// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO
import Testing

/// ADR 0101: the menu bar's jar is drawn by `design/source/menubar-icon.swift` and `menubar-glyphs.swift` for 18 pt (18
/// px
/// at 1x, 36 px at 2x), black and alpha only, so the system tints it. A hand-edited or re-exported PNG fails here.
@Suite("The menu bar icon assets")
struct MenuBarIconAssetsTests {
    private struct Ink {
        let width: Int
        let height: Int
        let alpha: [UInt8]
        let red: [UInt8]
        let green: [UInt8]
        let blue: [UInt8]

        func rowsWithInk() -> [Int] {
            (0..<height).filter { row in (0..<width).contains { alpha[row * width + $0] > 0 } }
        }

        func columns(inRows rows: ClosedRange<Int>) -> ClosedRange<Int>? {
            let inked = (0..<width).filter { column in rows.contains { alpha[$0 * width + column] > 0 } }
            guard let first = inked.first, let last = inked.last else { return nil }
            return first...last
        }

        func rows(_ rows: ClosedRange<Int>) -> [UInt8] {
            Array(alpha[(rows.lowerBound * width)..<((rows.upperBound + 1) * width)])
        }
    }

    private let catalog = SourceTree.repositoryRoot.appendingPathComponent("Sources/Resources/Assets.xcassets")
    private static let imageSets = [
        "MenuBarIcon", "MenuBarIconCapture1", "MenuBarIconCapture2", "MenuBarIconCapture3",
        "MenuBarIconLocked", "MenuBarIconHidden", "MenuBarIconPaused"
    ]

    private func file(_ set: String, scale: Int) -> URL {
        let stem = set == "MenuBarIcon" ? "menubar" : set
        return catalog.appendingPathComponent("\(set).imageset/\(stem)@\(scale)x.png")
    }

    private func ink(at url: URL) throws -> Ink {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil), "cannot open \(url.lastPathComponent)")
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        func plane(_ offset: Int) -> [UInt8] {
            stride(from: offset, to: bytes.count, by: 4).map { bytes[$0] }
        }
        return Ink(width: width, height: height, alpha: plane(3), red: plane(0), green: plane(1), blue: plane(2))
    }

    @Test("every menu bar image is 18 px at 1x and 36 px at 2x, black and alpha only, and a template image")
    func whenImagesAreRead_thenTheyAreSquareBlackAndTemplates() throws {
        for set in Self.imageSets {
            for (scale, side) in [(1, 18), (2, 36)] {
                let pixels = try ink(at: file(set, scale: scale))
                #expect(pixels.width == side && pixels.height == side, "\(set)@\(scale)x is not \(side) px square")
                #expect(pixels.alpha.contains { $0 > 0 }, "\(set)@\(scale)x is empty")
                #expect(
                    pixels.red.allSatisfy { $0 == 0 } && pixels.green.allSatisfy { $0 == 0 } &&
                        pixels.blue.allSatisfy { $0 == 0 },
                    "\(set)@\(scale)x has a pixel that is not black"
                )
            }
            let contents = try String(
                contentsOf: catalog.appendingPathComponent("\(set).imageset/Contents.json"), encoding: .utf8
            )
            #expect(contents.contains("\"template-rendering-intent\" : \"template\""), "\(set) is not a template")
        }
    }

    @Test("the standing jar has the hinted proportions: a 20 x 5 lid, a 3 px gap and a 28 x 24 body at 2x")
    func whenBaseIsRead_thenLidGapAndBodyAreOnTheirPixels() throws {
        let base = try ink(at: file("MenuBarIcon", scale: 2))
        let rows = base.rowsWithInk()
        #expect(rows.first == 2 && rows.last == 33)
        #expect(Set(rows) == Set(2...6).union(10...33), "the lid is rows 2...6, a 3 px gap, the body 10...33")
        #expect(base.columns(inRows: 2...6) == 8...27)
        #expect(base.columns(inRows: 10...33) == 4...31)
    }

    @Test("at 1x the jar is a 10 x 2 lid, a 2 px gap and a 14 x 12 body")
    func whenBaseIsRead_thenOneXLidGapAndBodyAreOnTheirPixels() throws {
        let base = try ink(at: file("MenuBarIcon", scale: 1))
        #expect(Set(base.rowsWithInk()) == Set(1...2).union(5...16))
        #expect(base.columns(inRows: 1...2) == 4...13)
        #expect(base.columns(inRows: 5...16) == 2...15)
    }

    @Test("a capture frame is the standing jar with only the lid raised: 1, 2 and 1 px at 2x, 1 px at 1x")
    func whenCaptureFramesAreRead_thenOnlyTheLidMoves() throws {
        let lift2x = [1: 1, 2: 2, 3: 1]
        let base2x = try ink(at: file("MenuBarIcon", scale: 2))
        let base1x = try ink(at: file("MenuBarIcon", scale: 1))
        for (frame, rise) in lift2x {
            let set = "MenuBarIconCapture\(frame)"
            let big = try ink(at: file(set, scale: 2))
            #expect(
                Set(big.rowsWithInk()) == Set((2 - rise)...(6 - rise)).union(10...33),
                "\(set)@2x lid is not \(rise) px up"
            )
            #expect(big.rows(10...33) == base2x.rows(10...33), "\(set)@2x changed the body")
            #expect(big.columns(inRows: (2 - rise)...(6 - rise)) == 8...27)
            let small = try ink(at: file(set, scale: 1))
            #expect(Set(small.rowsWithInk()) == Set(0...1).union(5...16), "\(set)@1x lid is not 1 px up")
            #expect(small.rows(5...16) == base1x.rows(5...16), "\(set)@1x changed the body")
        }
    }

    @Test("a badge state keeps the standing jar's lid and carries its badge in the lower right corner")
    func whenBadgeStatesAreRead_thenLidIsTheStandingOne() throws {
        let base = try ink(at: file("MenuBarIcon", scale: 2))
        for set in ["MenuBarIconLocked", "MenuBarIconHidden", "MenuBarIconPaused"] {
            let badge = try ink(at: file(set, scale: 2))
            #expect(badge.rows(0...8) == base.rows(0...8), "\(set) moved the lid")
            #expect(badge.alpha != base.alpha, "\(set) has no badge")
        }
    }

    @Test("the status item shows the jar at 18 pt, never stretched to 20, and the lift runs only in a normal launch")
    func whenSourcesAreScanned_thenTheGlyphIsEighteenPoints() throws {
        let glyph = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("App/StatusItemGlyph.swift"),
            encoding: .utf8
        )
        #expect(glyph.contains("static let sizeInPoints: CGFloat = 18"))
        let menu = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("App/AppDelegate+StatusMenu.swift"), encoding: .utf8
        )
        #expect(!menu.contains("NSSize(width:"), "the status item sizes its image in StatusItemGlyph only")
        #expect(menu.contains("if LaunchMode.current.usesSystemIntegrations { startLidLift() }"))
    }
}
