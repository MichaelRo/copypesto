// SPDX-License-Identifier: MIT
import SwiftUI
import UIKit

/// A GIF's frames played by UIKit (SwiftUI's `Image` shows only the first frame). It fills or fits its space, as the
/// still picture beside it would.
struct AnimatedPicture: UIViewRepresentable {
    let animation: GIFFrames.Animation
    let fills: Bool

    func makeUIView(context _: Context) -> UIImageView {
        let view = AnimatedImageView()
        view.clipsToBounds = true
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: UIImageView, context _: Context) {
        view.contentMode = fills ? .scaleAspectFill : .scaleAspectFit
        let changed = view.animationImages?.first !== animation.frames.first
            || view.animationImages?.count != animation.frames.count
            || view.animationDuration != animation.duration
        if changed {
            view.image = animation.frames.first
            view.animationImages = animation.frames
            view.animationDuration = animation.duration
        }
        if view.window != nil, !view.isAnimating, !UIAccessibility.isReduceMotionEnabled {
            view.startAnimating()
        }
    }

    static func dismantleUIView(_ view: UIImageView, coordinator _: ()) {
        view.stopAnimating()
        view.animationImages = nil
    }
}

/// UIKit silently ignores `startAnimating()` when called before the view is attached to a window, and CoreAnimation
/// drops `CAKeyframeAnimation` on scene transitions or lazy grid mounts; resuming on window/superview/layout/active
/// keeps GIFs animating without requiring a scroll or tap.
private final class AnimatedImageView: UIImageView {
    private var activeObserver: (any NSObjectProtocol)?

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            if let activeObserver {
                NotificationCenter.default.removeObserver(activeObserver)
                self.activeObserver = nil
            }
        } else if activeObserver == nil {
            activeObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.resumeAnimationIfNeeded()
                }
            }
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        resumeAnimationIfNeeded()
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        resumeAnimationIfNeeded()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        resumeAnimationIfNeeded()
    }

    private func resumeAnimationIfNeeded() {
        guard window != nil,
              animationImages != nil,
              !isAnimating,
              !UIAccessibility.isReduceMotionEnabled else { return }
        startAnimating()
    }
}
