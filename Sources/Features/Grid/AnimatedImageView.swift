// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import QuartzCore
import SwiftUI

/// Wraps `NSImageView` so multi-frame GIFs can play in lockstep across the shelf card and the hover card.
/// `Image(nsImage:)` only renders the first frame; this view steps frames against a shared monotonic clock when
/// `animates` is true and holds the first frame otherwise.
struct AnimatedImageView: NSViewRepresentable {
    let image: NSImage
    var animates = true
    var contentMode: NSImageScaling = .scaleProportionallyUpOrDown
    var aspectFit = false

    static func sizeThatFits(imageSize: CGSize, proposal: ProposedViewSize) -> CGSize? {
        guard imageSize.width > 0, imageSize.height > 0 else { return nil }
        let aspect = imageSize.width / imageSize.height
        let targetWidth = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? imageSize.width
        let targetHeight = proposal.height.flatMap { $0.isFinite ? $0 : nil } ?? (targetWidth / aspect)
        let scaledHeight = min(targetHeight, targetWidth / aspect)
        let scaledWidth = min(targetWidth, scaledHeight * aspect)
        return CGSize(width: scaledWidth, height: scaledHeight)
    }

    static func aspectFillRect(imageSize: CGSize, in bounds: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else {
            return bounds
        }
        let scale = max(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        return CGRect(
            x: bounds.midX - width / 2,
            y: bounds.midY - height / 2,
            width: width,
            height: height
        )
    }

    func makeNSView(context _: Context) -> SynchronizedGIFImageView {
        let view = SynchronizedGIFImageView()
        view.imageAlignment = .alignCenter
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        view.configure(image: image, animates: animates, scaling: contentMode, aspectFit: aspectFit)
        return view
    }

    func updateNSView(_ nsView: SynchronizedGIFImageView, context _: Context) {
        nsView.configure(image: image, animates: animates, scaling: contentMode, aspectFit: aspectFit)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView _: SynchronizedGIFImageView, context _: Context) -> CGSize? {
        if aspectFit {
            return Self.sizeThatFits(imageSize: image.size, proposal: proposal)
        }
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? image.size.width
        let height = proposal.height.flatMap { $0.isFinite ? $0 : nil } ?? image.size.height
        return CGSize(width: width, height: height)
    }
}

@MainActor
final class SynchronizedGIFImageView: NSImageView {
    private(set) var shouldAnimate = false
    private var usesAspectFill = false
    var lastRenderedFrameIndex: Int?
    fileprivate(set) var isPlaying = false

    /// A shelf that closed keeps its views and their window, so a window alone does not mean anyone sees the picture.
    fileprivate var isSeen: Bool {
        guard let window else { return false }
        return window.isVisible && window.occlusionState.contains(.visible)
    }

    override var wantsUpdateLayer: Bool {
        false
    }

    func configure(image: NSImage, animates: Bool, scaling: NSImageScaling, aspectFit: Bool = false) {
        let changedImage = self.image !== image
        if changedImage {
            self.image = image
            lastRenderedFrameIndex = nil
        }
        let nextAspectFill = !aspectFit
        if usesAspectFill != nextAspectFill {
            usesAspectFill = nextAspectFill
            needsDisplay = true
        }
        imageScaling = scaling
        layer?.contentsGravity = aspectFit ? .resizeAspect : .resizeAspectFill
        super.animates = false
        shouldAnimate = animates
        AnimatedGIFClock.shared.updateMembership(for: self)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard usesAspectFill else {
            super.draw(dirtyRect)
            return
        }
        guard let image, let context = NSGraphicsContext.current else { return }
        context.saveGraphicsState()
        NSBezierPath(rect: bounds).addClip()
        let targetRect = AnimatedImageView.aspectFillRect(imageSize: image.size, in: bounds)
        image.draw(in: targetRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        context.restoreGraphicsState()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        guard let newWindow else { return }
        center.addObserver(
            self, selector: #selector(occlusionChanged), name: NSWindow.didChangeOcclusionStateNotification,
            object: newWindow
        )
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        AnimatedGIFClock.shared.updateMembership(for: self)
    }

    @objc
    private func occlusionChanged() {
        AnimatedGIFClock.shared.updateMembership(for: self)
    }
}

@MainActor
private final class AnimatedGIFClock {
    static let shared = AnimatedGIFClock()

    private final class DurationBox {
        let durations: [TimeInterval]
        init(_ durations: [TimeInterval]) {
            self.durations = durations
        }
    }

    private let activeViews = NSHashTable<SynchronizedGIFImageView>.weakObjects()
    private let durationsByRep = NSMapTable<NSBitmapImageRep, DurationBox>.weakToStrongObjects()
    private var timer: Timer?

    func updateMembership(for view: SynchronizedGIFImageView) {
        guard let rep = bitmapRep(in: view.image), frameCount(of: rep) > 1 else {
            remove(view)
            return
        }
        if view.isSeen, view.shouldAnimate {
            activeViews.add(view)
            view.isPlaying = true
            syncFrame(for: view, rep: rep, uptime: ProcessInfo.processInfo.systemUptime)
            startTimerIfNeeded()
        } else {
            if !view.shouldAnimate {
                setFrame(0, on: rep, for: view)
            }
            remove(view)
        }
    }

    private func remove(_ view: SynchronizedGIFImageView) {
        activeViews.remove(view)
        view.isPlaying = false
        stopTimerIfIdle()
    }

    private func startTimerIfNeeded() {
        guard timer == nil else { return }
        let newTimer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func stopTimerIfIdle() {
        if activeViews.allObjects.isEmpty {
            timer?.invalidate()
            timer = nil
            durationsByRep.removeAllObjects()
        }
    }

    private func tick() {
        let views = activeViews.allObjects
        guard !views.isEmpty else { return stopTimerIfIdle() }
        let uptime = ProcessInfo.processInfo.systemUptime
        for view in views {
            guard view.isSeen else {
                remove(view)
                continue
            }
            guard let rep = bitmapRep(in: view.image) else { continue }
            syncFrame(for: view, rep: rep, uptime: uptime)
        }
    }

    private func syncFrame(for view: SynchronizedGIFImageView, rep: NSBitmapImageRep, uptime: TimeInterval) {
        let durations = frameDurations(for: rep)
        let target = AnimatedImagePlayback.frameIndex(at: uptime, durations: durations)
        setFrame(target, on: rep, for: view)
    }

    private func setFrame(_ index: Int, on rep: NSBitmapImageRep, for view: SynchronizedGIFImageView) {
        guard view.lastRenderedFrameIndex != index else { return }
        let current = rep.value(forProperty: .currentFrame) as? Int
        if current != index {
            rep.setProperty(.currentFrame, withValue: index)
        }
        view.lastRenderedFrameIndex = index
        view.needsDisplay = true
    }

    private func bitmapRep(in image: NSImage?) -> NSBitmapImageRep? {
        image?.representations.compactMap { $0 as? NSBitmapImageRep }.first
    }

    private func frameCount(of rep: NSBitmapImageRep) -> Int {
        rep.value(forProperty: .frameCount) as? Int ?? 1
    }

    private func frameDurations(for rep: NSBitmapImageRep) -> [TimeInterval] {
        if let cached = durationsByRep.object(forKey: rep) { return cached.durations }
        let count = frameCount(of: rep)
        let saved = rep.value(forProperty: .currentFrame) as? Int ?? 0
        var durations: [TimeInterval] = []
        durations.reserveCapacity(count)
        for index in 0..<count {
            rep.setProperty(.currentFrame, withValue: index)
            let raw = (rep.value(forProperty: .currentFrameDuration) as? NSNumber)?.doubleValue ?? 0.10
            durations.append(AnimatedImagePlayback.normalizedDuration(raw))
        }
        rep.setProperty(.currentFrame, withValue: saved)
        durationsByRep.setObject(DurationBox(durations), forKey: rep)
        return durations
    }
}
