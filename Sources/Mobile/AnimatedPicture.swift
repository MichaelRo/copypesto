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
/// decoding frames off `@MainActor` inside a dedicated actor with `byPreparingForDisplay()` so scrolling and playback
/// stay smooth on 120 Hz ProMotion displays (I1).
final class AnimatedImageView: UIImageView {
    private actor FrameDecoder {
        private var animationID: UUID?
        private var source: CGImageSource?

        func decode(animation: GIFFrames.Animation, index: Int) async -> UIImage? {
            if animationID != animation.id {
                animationID = animation.id
                source = CGImageSourceCreateWithData(
                    animation.data as CFData,
                    [kCGImageSourceShouldCache: false] as CFDictionary
                )
            }
            guard let source, let raw = animation.decodeFrame(at: index, from: source) else { return nil }
            return await raw.byPreparingForDisplay() ?? raw
        }

        func reset() {
            animationID = nil
            source = nil
        }
    }

    private let decoder = FrameDecoder()
    private var currentAnimation: GIFFrames.Animation?
    private var cachedDurations: [TimeInterval] = []
    private var lastRenderedIndex: Int?
    private var decodeTask: Task<Void, Never>?
    private var decodeGeneration: UInt64 = 0
    private var displayLink: CADisplayLink?
    private var activeObserver: (any NSObjectProtocol)?
    private var resignObserver: (any NSObjectProtocol)?
    private var reduceMotionObserver: (any NSObjectProtocol)?

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            pauseAndReleaseDecoder()
            if let activeObserver {
                NotificationCenter.default.removeObserver(activeObserver)
                self.activeObserver = nil
            }
            if let resignObserver {
                NotificationCenter.default.removeObserver(resignObserver)
                self.resignObserver = nil
            }
            if let reduceMotionObserver {
                NotificationCenter.default.removeObserver(reduceMotionObserver)
                self.reduceMotionObserver = nil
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
                    self?.pauseAndReleaseDecoder()
                }
            }
            reduceMotionObserver = NotificationCenter.default.addObserver(
                forName: UIAccessibility.reduceMotionStatusDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.updateDisplayLink()
                }
            }
        }
    }

    func configure(with animation: GIFFrames.Animation) {
        if currentAnimation?.id == animation.id {
            updateDisplayLink()
            return
        }
        decodeGeneration &+= 1
        decodeTask?.cancel()
        decodeTask = nil
        displayLink?.invalidate()
        displayLink = nil
        currentAnimation = animation
        cachedDurations = animation.durations
        lastRenderedIndex = 0
        image = animation.firstFrame
        updateDisplayLink()
    }

    func stopStreaming() {
        pauseAndReleaseDecoder()
        cachedDurations = []
        currentAnimation = nil
        lastRenderedIndex = nil
    }

    private func pauseAndReleaseDecoder() {
        decodeGeneration &+= 1
        decodeTask?.cancel()
        decodeTask = nil
        displayLink?.invalidate()
        displayLink = nil
        let decoder = decoder
        Task { await decoder.reset() }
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
        guard let animation = currentAnimation, animation.frameCount > 1, window != nil else {
            updateDisplayLink()
            return
        }
        let target = AnimatedImagePlayback.frameIndex(
            at: timestamp,
            durations: cachedDurations
        )
        guard lastRenderedIndex != target else { return }
        if target == 0 {
            decodeGeneration &+= 1
            decodeTask?.cancel()
            decodeTask = nil
            image = animation.firstFrame
            lastRenderedIndex = 0
            return
        }
        guard decodeTask == nil else { return }
        let generation = decodeGeneration
        let decoder = decoder
        decodeTask = Task(priority: .userInitiated) { [weak self] in
            let prepared = await decoder.decode(animation: animation, index: target)
            guard let self, self.decodeGeneration == generation else { return }
            self.decodeTask = nil
            guard !Task.isCancelled, self.window != nil, let prepared else { return }
            self.image = prepared
            self.lastRenderedIndex = target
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
