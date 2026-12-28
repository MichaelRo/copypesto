// SPDX-License-Identifier: MIT
import AppKit
import SwiftUI
import Testing
@testable import Pesto

@Suite("SampleCardStrip")
@MainActor
struct SampleCardStripTests {
    @Test("the sample clips build, one for each kind, in a store of their own")
    func samplesBuild() throws {
        let samples = try #require(SampleCardStrip.Samples.make(kinds: SampleCardStrip.Kind.allCases))

        #expect(samples.items.count == SampleCardStrip.Kind.allCases.count)
        #expect(Set(samples.items.map(\.typeRaw)).count >= 4, "the strip should show several kinds of clip")
        let link = try #require(samples.items.first { $0.type == .url })
        #expect(link.linkPreviewFetched, "sample links must not trigger network fetches")
    }

    @Test("a card that outlives its strip can still read its clip")
    func whenTheStripIsGone_thenItsClipsStillRead() throws {
        let items = try #require(SampleCardStrip.Samples.make(kinds: [.text, .link], marksLink: false)).items

        #expect(items.map(\.type) == [.text, .url])
    }

    @Test("sample cards actually render visible content and never draw as empty clear placeholders")
    func whenRendered_thenSampleStripDrawsVisibleCardPixels() throws {
        let view = SampleCardStrip(kinds: [.text, .link, .color], scale: 0.6)
            .background(Color.white)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 420, height: 140)
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let data = try #require(rep.bitmapData)
        let rowBytes = rep.bytesPerRow
        let bpp = rep.bitsPerPixel / 8
        var nonWhitePixels = 0
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                let off = y * rowBytes + x * bpp
                if data[off] < 245 || data[off + 1] < 245 || data[off + 2] < 245 {
                    nonWhitePixels += 1
                }
            }
        }
        #expect(nonWhitePixels > 500, "SampleCardStrip rendered blank (\(nonWhitePixels) non-white pixels)")
    }
}
