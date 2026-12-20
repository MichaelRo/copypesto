// SPDX-License-Identifier: MIT
import ImageIO
import PestoCore
import SwiftUI
import UIKit

/// A GIF's frames streamed by UIKit on a `CADisplayLink` synced to `AnimatedImagePlayback` (SwiftUI's `Image` shows
/// only the first frame, and `UIImageView.animationImages` flattens per-frame delays).
struct AnimatedPicture: UIViewRepresentable {
    let animation: GIFFrames.Animation
    let fills: Bool

    func makeUIView(context _: Context) -> AnimatedImageView {
        let view = AnimatedImageView()
        view.clipsToBounds = true
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: AnimatedImageView, context _: Context) {
        view.contentMode = fills ? .scaleAspectFill : .scaleAspectFit
        view.configure(with: animation)
    }

    static func dismantleUIView(_ view: AnimatedImageView, coordinator _: ()) {
        view.stopStreaming()
    }
}

/// Streams one decoded GIF frame at a time via `CADisplayLink` + `AnimatedImagePlayback.frameIndex(at:durations:)`,
/// resuming on window/superview/active transitions so GIFs stay smooth without requiring a scroll or tap.
final class AnimatedImageView: UIImageView {
    private var currentAnimation: GIFFrames.Animation?
    private var source: CGImageSource?
    private var lastRenderedIndex: Int?
    private var displayLink: CADisplayLink?
    private var activeObserver: (any NSObjectProtocol)?
    private var resignObserver: (any NSObjectProtocol)?

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            displayLink?.invalidate()
            displayLink = nil
            if let activeObserver {
                NotificationCenter.default.removeObserver(activeObserver)
                self.activeObserver = nil
            }
            if let resignObserver {
                NotificationCenter.default.removeObserver(resignObserver)
                self.resignObserver = nil
            }
        } else if activeObserver == nil {
            activeObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.updateDisplayLink()
                }
            }
            resignObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.displayLink?.invalidate()
                    self?.displayLink = nil
                }
            }
        }
    }

    func configure(with animation: GIFFrames.Animation) {
        if currentAnimation?.id == animation.id {
            updateDisplayLink()
            return
        }
        stopStreaming()
        currentAnimation = animation
        source = CGImageSourceCreateWithData(
            animation.data as CFData,
            [kCGImageSourceShouldCache: false] as CFDictionary
        )
        lastRenderedIndex = 0
        image = animation.firstFrame
        updateDisplayLink()
    }

    func stopStreaming() {
        displayLink?.invalidate()
        displayLink = nil
        source = nil
        currentAnimation = nil
        lastRenderedIndex = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateDisplayLink()
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        updateDisplayLink()
    }

    private func updateDisplayLink() {
        let count = currentAnimation?.frameCount ?? 0
        let shouldAnimate = window != nil
            && count > 1
            && source != nil
            && !UIAccessibility.isReduceMotionEnabled
        if shouldAnimate {
            guard displayLink == nil else { return }
            let link = CADisplayLink(
                target: DisplayLinkProxy(target: self),
                selector: #selector(DisplayLinkProxy.tick(_:))
            )
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 30)
            link.add(to: .main, forMode: .default)
            displayLink = link
        } else {
            displayLink?.invalidate()
            displayLink = nil
        }
    }

    fileprivate func handleTick(timestamp: CFTimeInterval) {
        guard let animation = currentAnimation, let source, animation.frameCount > 1, window != nil else {
            updateDisplayLink()
            return
        }
        let target = AnimatedImagePlayback.frameIndex(
            at: timestamp,
            durations: animation.durations
        )
        guard lastRenderedIndex != target else { return }
        if target == 0 {
            image = animation.firstFrame
            lastRenderedIndex = 0
        } else if let frame = animation.decodeFrame(at: target, from: source) {
            image = frame
            lastRenderedIndex = target
        }
    }
}

private final class DisplayLinkProxy: NSObject {
    weak var target: AnimatedImageView?

    init(target: AnimatedImageView) {
        self.target = target
    }

    @objc
    @MainActor
    func tick(_ link: CADisplayLink) {
        guard let target else {
            link.invalidate()
            return
        }
        target.handleTick(timestamp: link.timestamp)
    }
}
