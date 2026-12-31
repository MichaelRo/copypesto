// SPDX-License-Identifier: MIT
import AppKit
import ImageIO
import QuartzCore
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import Pesto

@Suite("Animated image view and popover rendering")
@MainActor
struct AnimatedImageViewTests {
    @Test("when an animated image is wide, sizeThatFits preserves its aspect ratio within bounds")
    func whenWideImage_thenSizeThatFitsPreservesAspect() {
        let imageSize = CGSize(width: 480, height: 240)
        let proposal = ProposedViewSize(width: 288, height: 180)
        let size = AnimatedImageView.sizeThatFits(imageSize: imageSize, proposal: proposal)

        #expect(size != nil)
        if let size {
            #expect(size.width == 288)
            #expect(size.height == 144)
        }
    }

    @Test("when an animated image is tall, sizeThatFits preserves its aspect ratio within bounds")
    func whenTallImage_thenSizeThatFitsPreservesAspect() {
        let imageSize = CGSize(width: 200, height: 400)
        let proposal = ProposedViewSize(width: 288, height: 180)
        let size = AnimatedImageView.sizeThatFits(imageSize: imageSize, proposal: proposal)

        #expect(size != nil)
        if let size {
            #expect(size.width == 90)
            #expect(size.height == 180)
        }
    }

    @Test("when SynchronizedGIFImageView is created and configured with aspectFit, its contentsGravity is resizeAspect")
    func whenConfigured_thenContentsGravityIsResizeAspect() {
        let image = NSImage(size: NSSize(width: 320, height: 240))
        let imageView = SynchronizedGIFImageView()
        imageView.wantsLayer = true
        imageView.configure(image: image, animates: false, scaling: .scaleProportionallyUpOrDown, aspectFit: true)

        #expect(imageView.layer?.contentsGravity == .resizeAspect)
    }

    @Test("when hosting AnimatedImageView in a constrained frame, fitting size respects aspect fit")
    func whenHostedInSwiftUI_thenFittingSizeRespectsAspectFit() {
        let image = NSImage(size: NSSize(width: 480, height: 240))
        let aspect = image.size.width / image.size.height

        struct ContainerView: View {
            let img: NSImage
            let asp: CGFloat
            var body: some View {
                VStack {
                    AnimatedImageView(image: img, animates: false, aspectFit: true)
                        .aspectRatio(asp, contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 180)
                }
                .frame(width: 288)
            }
        }

        let host = NSHostingController(rootView: ContainerView(img: image, asp: aspect))
        let fitting = host.view.fittingSize
        #expect(fitting.width == 288)
        #expect(fitting.height == 144)
    }

    @Test("when proposal has infinite dimensions, sizeThatFits falls back gracefully")
    func whenInfiniteProposal_thenFallsBackGracefully() {
        let imageSize = CGSize(width: 300, height: 150)
        let infiniteProposal = ProposedViewSize(width: .infinity, height: .infinity)
        let size = AnimatedImageView.sizeThatFits(imageSize: imageSize, proposal: infiniteProposal)
        #expect(size != nil)
        if let size {
            #expect(size.width.isFinite)
            #expect(size.height.isFinite)
            #expect(size.width == 300)
            #expect(size.height == 150)
        }
    }

    @Test("wide GIF in square bounds scales to fill height and centers horizontally")
    func whenWideImageInSquareBounds_thenAspectFillCoversBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 160, height: 140)
        let rect = AnimatedImageView.aspectFillRect(imageSize: CGSize(width: 400, height: 200), in: bounds)
        #expect(rect.height == 140)
        #expect(rect.width == 280)
        #expect(rect.minX == -60)
        #expect(rect.minY == 0)
    }

    @Test("tall GIF in square bounds scales to fill width and centers vertically")
    func whenTallImageInSquareBounds_thenAspectFillCoversBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 160, height: 140)
        let rect = AnimatedImageView.aspectFillRect(imageSize: CGSize(width: 100, height: 200), in: bounds)
        #expect(rect.width == 160)
        #expect(rect.height == 320)
        #expect(rect.minX == 0)
        #expect(rect.minY == -90)
    }

    @Test("zero-sized image or bounds returns bounds safely")
    func whenZeroSize_thenReturnsBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 160, height: 140)
        #expect(AnimatedImageView.aspectFillRect(imageSize: .zero, in: bounds) == bounds)
        #expect(AnimatedImageView.aspectFillRect(imageSize: CGSize(width: 100, height: 100), in: .zero) == .zero)
    }

    @Test("SynchronizedGIFImageView uses wantsUpdateLayer for direct CALayer.contents swaps (P1-2)")
    func whenCreated_thenWantsUpdateLayerIsTrueAndClockPausesWhileScrolling() {
        let imageView = SynchronizedGIFImageView()
        imageView.wantsLayer = true
        #expect(imageView.wantsUpdateLayer)

        let image = NSImage(size: NSSize(width: 64, height: 64))
        image.lockFocus()
        NSColor.systemGreen.setFill()
        NSRect(x: 0, y: 0, width: 64, height: 64).fill()
        image.unlockFocus()
        imageView.configure(image: image, animates: false, scaling: .scaleProportionallyUpOrDown, aspectFit: false)
        imageView.updateLayer()
        #expect(imageView.layer?.contents != nil)
        #expect(imageView.layer?.contentsGravity == .resizeAspectFill)
        #expect(imageView.layer?.masksToBounds == true)

        AnimatedGIFClock.shared.setScrolling(true)
        #expect(AnimatedGIFClock.shared.isScrolling)
        AnimatedGIFClock.shared.setScrolling(false)
        #expect(!AnimatedGIFClock.shared.isScrolling)
    }

    @Test("a GIF moves only while its window can be seen, so a closed shelf costs nothing")
    func whenWindowIsHidden_thenGIFStopsUntilItIsSeenAgain() throws {
        let window = SeenWindow(
            contentRect: NSRect(x: 0, y: 0, width: 40, height: 40), styleMask: .borderless, backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        let view = SynchronizedGIFImageView(frame: NSRect(x: 0, y: 0, width: 40, height: 40))
        try view.configure(image: movingGIF(), animates: true, scaling: .scaleProportionallyUpOrDown)
        #expect(!view.isPlaying, "it is in no window")

        window.contentView?.addSubview(view)
        #expect(view.isPlaying)

        window.isSeen = false
        #expect(!view.isPlaying)

        window.isSeen = true
        #expect(view.isPlaying)

        view.removeFromSuperview()
        #expect(!view.isPlaying)
    }

    private func movingGIF() throws -> NSImage {
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            data,
            UTType.gif.identifier as CFString,
            2,
            nil
        ))
        for shade in [0.2, 0.8] {
            let context = try #require(CGContext(
                data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.setFillColor(CGColor(gray: shade, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
            try CGImageDestinationAddImage(destination, #require(context.makeImage()), nil)
        }
        try #require(CGImageDestinationFinalize(destination))
        return try #require(NSImage(data: data as Data))
    }
}

/// A window whose being seen a test decides, since nothing is on screen while tests run.
private final class SeenWindow: NSWindow {
    var isSeen = true {
        didSet {
            NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self)
        }
    }

    override var isVisible: Bool {
        isSeen
    }

    override var occlusionState: NSWindow.OcclusionState {
        isSeen ? .visible : []
    }
}
