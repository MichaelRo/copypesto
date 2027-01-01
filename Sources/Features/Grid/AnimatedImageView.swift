// SPDX-License-Identifier: MIT
import AppKit
import CoreGraphics
import PestoCore
import QuartzCore
import SwiftUI

/// Wraps `NSView` so multi-frame GIFs can play in lockstep across the shelf card and the hover card via direct
/// `CALayer.contents` swaps at native frame intervals (never 60 Hz CPU `draw(_:)` redraws).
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
    fileprivate var currentCGFrame: CGImage?
    private var fallbackCGFrame: CGImage?

    /// A shelf that closed keeps its views and their window, so a window alone does not mean anyone sees the picture.
    fileprivate var isSeen: Bool {
        guard let window else { return false }
        return window.isVisible && window.occlusionState.contains(.visible)
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    func configure(image: NSImage, animates: Bool, scaling: NSImageScaling, aspectFit: Bool = false) {
        let changedImage = self.image !== image
        if changedImage {
            self.image = image
            lastRenderedFrameIndex = nil
            currentCGFrame = nil
            fallbackCGFrame = Self.extractCGImage(from: image)
        }
        let nextAspectFill = !aspectFit
        if usesAspectFill != nextAspectFill {
            usesAspectFill = nextAspectFill
            needsDisplay = true
        }
        imageScaling = scaling
        layer?.contentsGravity = aspectFit ? .resizeAspect : .resizeAspectFill
        layer?.masksToBounds = true
        super.animates = false
        shouldAnimate = animates
        AnimatedGIFClock.shared.updateMembership(for: self)
        if changedImage || currentCGFrame == nil {
            needsDisplay = true
        }
    }

    override func updateLayer() {
        guard let layer else { return }
        layer.contentsGravity = usesAspectFill ? .resizeAspectFill : .resizeAspect
        layer.masksToBounds = true
        layer.contentsScale = window?.backingScaleFactor ?? 2
        if let cgFrame = currentCGFrame ?? fallbackCGFrame {
            layer.contents = cgFrame
        } else if let image {
            fallbackCGFrame = Self.extractCGImage(from: image)
            layer.contents = fallbackCGFrame
        } else {
            layer.contents = nil
        }
    }

    private static func extractCGImage(from image: NSImage) -> CGImage? {
        if let bitmap = image.representations.lazy.compactMap({ $0 as? NSBitmapImageRep }).first,
           let cg = bitmap.cgImage
        {
            return cg
        }
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    fileprivate func applyFrame(_ cgImage: CGImage?, index: Int) {
        lastRenderedFrameIndex = index
        currentCGFrame = cgImage
        needsDisplay = true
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
final class AnimatedGIFClock {
    static let shared = AnimatedGIFClock()

    private final class RepFrames {
        let durations: [TimeInterval]
        let totalDuration: TimeInterval
        var cgFrames: [Int: CGImage] = [:]
        var cachedBytes = 0
        var lastTouched: UInt64 = 0
        init(_ durations: [TimeInterval]) {
            self.durations = durations
            totalDuration = durations.reduce(0, +)
        }
    }

    private let activeViews = NSHashTable<SynchronizedGIFImageView>.weakObjects()
    private let framesByRep = NSMapTable<NSBitmapImageRep, RepFrames>.weakToStrongObjects()
    private var totalCachedBytes = 0
    private var touchCounter: UInt64 = 0
    private var timer: Timer?
    private var scrollingHosts: Set<GridHost> = []
    var isScrolling: Bool {
        !scrollingHosts.isEmpty
    }

    private static let minTickInterval: TimeInterval = 1.0 / 24.0
    private static let maxTickInterval: TimeInterval = 1.0
    /// Per-rep and global decoded frame byte caps (keep large hover/inspector GIFs well within the 150 MB budget).
    private static let maxCachedBytesPerRep = 12 * 1024 * 1024
    private static let maxTotalCachedBytes = 24 * 1024 * 1024
    private static let maxSingleFrameBytes = 2 * 1024 * 1024

    func clearFrames() {
        framesByRep.removeAllObjects()
        totalCachedBytes = 0
    }

    /// Pauses GIF frame ticks globally while any shelf host scrolls without invalidating SwiftUI card bodies (P0-5).
    /// Keyed per host so Shelf and Floating Window never clobber each other or get stuck paused on hide/lock.
    func setScrolling(_ scrolling: Bool, for host: GridHost = .shelf) {
        let wasScrolling = isScrolling
        if scrolling {
            scrollingHosts.insert(host)
        } else {
            scrollingHosts.remove(host)
        }
        guard wasScrolling != isScrolling else { return }
        if isScrolling {
            timer?.invalidate()
            timer = nil
        } else if !activeViews.allObjects.isEmpty {
            tick()
        }
    }

    func updateMembership(for view: SynchronizedGIFImageView) {
        guard let rep = bitmapRep(in: view.image), frameCount(of: rep) > 1 else {
            remove(view)
            return
        }
        if view.isSeen, view.shouldAnimate {
            activeViews.add(view)
            view.isPlaying = true
            let uptime = ProcessInfo.processInfo.systemUptime
            _ = syncFrame(for: view, rep: rep, uptime: uptime)
            if !isScrolling {
                scheduleNextTick(from: uptime)
            }
        } else {
            if !view.shouldAnimate || view.currentCGFrame == nil {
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

    private func stopTimerIfIdle() {
        if activeViews.allObjects.isEmpty {
            timer?.invalidate()
            timer = nil
            clearFrames()
        }
    }

    private func scheduleNextTick(from uptime: TimeInterval) {
        timer?.invalidate()
        timer = nil
        guard !isScrolling else { return }
        let views = activeViews.allObjects
        guard !views.isEmpty else {
            clearFrames()
            return
        }
        var soonest = Self.maxTickInterval
        for view in views {
            guard view.isSeen, let rep = bitmapRep(in: view.image) else { continue }
            let remaining = timeUntilNextFrame(for: rep, uptime: uptime)
            if remaining < soonest { soonest = remaining }
        }
        let interval = max(Self.minTickInterval, min(Self.maxTickInterval, soonest))
        let newTimer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func tick() {
        let views = activeViews.allObjects
        guard !views.isEmpty else { return stopTimerIfIdle() }
        let uptime = ProcessInfo.processInfo.systemUptime
        var anyActive = false
        for view in views {
            guard view.isSeen else {
                remove(view)
                continue
            }
            guard let rep = bitmapRep(in: view.image) else { continue }
            anyActive = true
            _ = syncFrame(for: view, rep: rep, uptime: uptime)
        }
        if anyActive {
            scheduleNextTick(from: uptime)
        } else {
            stopTimerIfIdle()
        }
    }

    private func syncFrame(for view: SynchronizedGIFImageView, rep: NSBitmapImageRep, uptime: TimeInterval) -> Int {
        let box = repFrames(for: rep)
        let target = AnimatedImagePlayback.frameIndex(at: uptime, durations: box.durations)
        setFrame(target, on: rep, for: view)
        return target
    }

    private func timeUntilNextFrame(for rep: NSBitmapImageRep, uptime: TimeInterval) -> TimeInterval {
        let box = repFrames(for: rep)
        guard box.totalDuration > 0, !box.durations.isEmpty else { return Self.maxTickInterval }
        var position = uptime.truncatingRemainder(dividingBy: box.totalDuration)
        if position < 0 { position += box.totalDuration }
        for duration in box.durations {
            if position < duration {
                return max(Self.minTickInterval, duration - position)
            }
            position -= duration
        }
        return box.durations[0]
    }

    private func setFrame(_ index: Int, on rep: NSBitmapImageRep, for view: SynchronizedGIFImageView) {
        guard view.lastRenderedFrameIndex != index else { return }
        let box = repFrames(for: rep)
        touchCounter &+= 1
        box.lastTouched = touchCounter
        let cgImage: CGImage?
        if let cached = box.cgFrames[index] {
            cgImage = cached
        } else {
            let current = rep.value(forProperty: .currentFrame) as? Int
            if current != index {
                rep.setProperty(.currentFrame, withValue: index)
            }
            cgImage = rep.cgImage
            if let cgImage {
                let frameBytes = cgImage.bytesPerRow * cgImage.height
                if frameBytes > 0, frameBytes <= Self.maxSingleFrameBytes {
                    if box.cachedBytes + frameBytes > Self.maxCachedBytesPerRep {
                        totalCachedBytes = max(0, totalCachedBytes - box.cachedBytes)
                        box.cgFrames.removeAll(keepingCapacity: true)
                        box.cachedBytes = 0
                    }
                    evictOldestRepsIfNeeded(adding: frameBytes, keeping: box)
                    box.cgFrames[index] = cgImage
                    box.cachedBytes += frameBytes
                    totalCachedBytes += frameBytes
                }
            }
        }
        view.applyFrame(cgImage, index: index)
    }

    private func evictOldestRepsIfNeeded(adding incomingBytes: Int, keeping current: RepFrames) {
        guard totalCachedBytes + incomingBytes > Self.maxTotalCachedBytes else { return }
        var liveTotal = 0
        var candidates: [RepFrames] = []
        let enumerator = framesByRep.objectEnumerator()
        while let next = enumerator?.nextObject() as? RepFrames {
            liveTotal += next.cachedBytes
            if next !== current, next.cachedBytes > 0 {
                candidates.append(next)
            }
        }
        totalCachedBytes = liveTotal
        guard totalCachedBytes + incomingBytes > Self.maxTotalCachedBytes else { return }
        candidates.sort { $0.lastTouched < $1.lastTouched }
        for victim in candidates where totalCachedBytes + incomingBytes > Self.maxTotalCachedBytes {
            totalCachedBytes = max(0, totalCachedBytes - victim.cachedBytes)
            victim.cgFrames.removeAll(keepingCapacity: false)
            victim.cachedBytes = 0
        }
    }

    private func bitmapRep(in image: NSImage?) -> NSBitmapImageRep? {
        image?.representations.compactMap { $0 as? NSBitmapImageRep }.first
    }

    private func frameCount(of rep: NSBitmapImageRep) -> Int {
        rep.value(forProperty: .frameCount) as? Int ?? 1
    }

    private func repFrames(for rep: NSBitmapImageRep) -> RepFrames {
        if let cached = framesByRep.object(forKey: rep) { return cached }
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
        let box = RepFrames(durations)
        framesByRep.setObject(box, forKey: rep)
        return box
    }
}
