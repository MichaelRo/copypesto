// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import PestoMobile

@Suite("A GIF plays on a card only when it may, and only in bounded memory")
struct GIFFramesTests {
    private func gif(frames: Int, side: Int, delay: Double) throws -> Data {
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            output, UTType.gif.identifier as CFString, frames, nil
        ))
        // Scale 1 and a dot that moves: ImageIO merges frames that look alike once quantized, so slowly shifting
        // colors kept 93 of 2,001 frames at the iPad simulator's 2x and the file slipped under the frame limit.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        for index in 0..<frames {
            let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
                .image { context in
                    UIColor(hue: CGFloat(index) / CGFloat(frames), saturation: 0.8, brightness: 0.9, alpha: 1).setFill()
                    context.fill(CGRect(x: 0, y: 0, width: side, height: side))
                    UIColor.black.setFill()
                    context.fill(CGRect(x: index % side, y: (index / side) % side, width: 1, height: 1))
                }
            let frame = try #require(image.cgImage)
            CGImageDestinationAddImage(
                destination, frame,
                [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary
            )
        }
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    @Test("it plays when animated, on screen, not covered and Reduce Motion is off; otherwise the first frame stays")
    func whenDeciding_thenEveryConditionCounts() {
        #expect(CardAnimation.plays(isAnimated: true, isOnScreen: true, isConcealed: false, reduceMotion: false))
        #expect(!CardAnimation.plays(isAnimated: false, isOnScreen: true, isConcealed: false, reduceMotion: false))
        #expect(!CardAnimation.plays(isAnimated: true, isOnScreen: false, isConcealed: false, reduceMotion: false))
        #expect(!CardAnimation.plays(isAnimated: true, isOnScreen: true, isConcealed: true, reduceMotion: false))
        #expect(!CardAnimation.plays(isAnimated: true, isOnScreen: true, isConcealed: false, reduceMotion: true))
    }

    @Test(
        "the context preview can play after its grid card is offscreen, but keeps covered and reduced-motion GIFs still"
    )
    func whenTheContextPreviewOwnsPlayback_thenGridVisibilityDoesNotStopIt() {
        #expect(CardAnimation.plays(
            isAnimated: true, isOnScreen: false, isMenuPreview: true, isConcealed: false, reduceMotion: false
        ))
        #expect(!CardAnimation.plays(
            isAnimated: true, isOnScreen: false, isMenuPreview: true, isConcealed: true, reduceMotion: false
        ))
        #expect(!CardAnimation.plays(
            isAnimated: true, isOnScreen: false, isMenuPreview: true, isConcealed: false, reduceMotion: true
        ))
    }

    @Test("the plan keeps as many frames as the bytes allow, dropped evenly")
    func whenPlanned_thenTheBudgetHolds() {
        #expect(GIFFrames.plan(total: 60, frameBytes: 1000, maxBytes: 100_000) == (60, 1))
        let plan = GIFFrames.plan(total: 60, frameBytes: 1000, maxBytes: 10_000)
        #expect(plan.count * 1000 <= 10_000)
        #expect(plan.step == 6)
        #expect(GIFFrames.plan(total: 60, frameBytes: 1000, maxBytes: 10).count == 1)
    }

    @Test("streaming GIF keeps all frames and per-frame delays without double-decimating")
    func whenDecoded_thenFramesAreBounded() async throws {
        let data = try gif(frames: 30, side: 400, delay: 0.05)
        let budget = GIFFrames.Budget.card

        let animation = try #require(await GIFFrames.decode(data, budget: budget))

        #expect(animation.frameCount == 30)
        #expect(animation.durations.count == 30)
        #expect(animation.byteCost <= budget.maxBytes)
        #expect(max(animation.firstFrame.size.width, animation.firstFrame.size.height) <= CGFloat(budget.maxPixel))
        #expect(abs(animation.duration - 1.5) < 0.05)
    }

    @Test("a still picture has no frames to play")
    func whenOneFrame_thenNothingPlays() async throws {
        #expect(try await GIFFrames.decode(gif(frames: 1, side: 50, delay: 0.1), budget: .card) == nil)
    }

    @Test("a GIF with more than 2000 frames is rejected before iterating frames")
    func whenOver2000Frames_thenNothingPlays() async throws {
        let huge = try gif(frames: 2001, side: 64, delay: 0.05)
        let source = try #require(CGImageSourceCreateWithData(huge as CFData, nil))
        try #require(CGImageSourceGetCount(source) == 2001, "the test file must really hold 2,001 frames")
        #expect(await GIFFrames.decode(huge, budget: .card) == nil)
    }
}
