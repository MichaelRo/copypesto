// SPDX-License-Identifier: MIT
import ImageIO
import SwiftUI
import UIKit

/// Streams one decoded GIF frame at a time via `CGImageSource` + `CADisplayLink` so keyboard extensions stay well
/// inside their ~48–60 MB RAM limit.
struct StreamingGIFView: UIViewRepresentable {
    let data: Data

    func makeUIView(context _: Context) -> StreamingGIFUIView {
        let view = StreamingGIFUIView()
        view.clipsToBounds = true
        view.contentMode = .scaleAspectFill
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: StreamingGIFUIView, context _: Context) {
        view.configure(with: data)
    }

    static func dismantleUIView(_ view: StreamingGIFUIView, coordinator _: ()) {
        view.stopStreaming()
    }
}

final class StreamingGIFUIView: UIImageView {
    private static let maxPixel = 180
    private var currentData: Data?
    private var source: CGImageSource?
    private var frameCount = 0
    private var currentFrameIndex = 0
    private var nextFrameTimestamp: CFTimeInterval = 0
    private var displayLink: CADisplayLink?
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
                    self?.updateDisplayLink()
                }
            }
        }
    }

    func configure(with data: Data) {
        guard currentData != data else {
            updateDisplayLink()
            return
        }
        stopStreaming()
        currentData = data
        guard let imageSource = CGImageSourceCreateWithData(
            data as CFData,
            [kCGImageSourceShouldCache: false] as CFDictionary
        ) else { return }
        let count = CGImageSourceGetCount(imageSource)
        guard count > 0, count <= 2000 else { return }
        source = imageSource
        frameCount = count
        currentFrameIndex = 0
        nextFrameTimestamp = 0
        image = decodeFrame(at: 0, from: imageSource)
        updateDisplayLink()
    }

    func stopStreaming() {
        displayLink?.invalidate()
        displayLink = nil
        source = nil
        frameCount = 0
        currentData = nil
        image = nil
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
        let shouldAnimate = window != nil
            && frameCount > 1
            && source != nil
            && !UIAccessibility.isReduceMotionEnabled
        if shouldAnimate {
            guard displayLink == nil else { return }
            let link = CADisplayLink(
                target: DisplayLinkProxy(target: self),
                selector: #selector(DisplayLinkProxy.tick(_:))
            )
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else {
            displayLink?.invalidate()
            displayLink = nil
        }
    }

    @objc
    fileprivate func handleTick(_ link: CADisplayLink) {
        guard let source, frameCount > 1, window != nil else {
            updateDisplayLink()
            return
        }
        if nextFrameTimestamp == 0 {
            nextFrameTimestamp = link.timestamp + frameDelay(at: currentFrameIndex, from: source)
            return
        }
        guard link.timestamp >= nextFrameTimestamp else { return }
        currentFrameIndex = (currentFrameIndex + 1) % frameCount
        if let frame = decodeFrame(at: currentFrameIndex, from: source) {
            image = frame
        }
        nextFrameTimestamp = link.timestamp + frameDelay(at: currentFrameIndex, from: source)
    }

    private func decodeFrame(at index: Int, from source: CGImageSource) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    private func frameDelay(at index: Int, from source: CGImageSource) -> CFTimeInterval {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] else { return 0.1 }
        let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double
        let clamped = gif[kCGImagePropertyGIFDelayTime] as? Double
        let delay = unclamped ?? clamped ?? 0.1
        return delay >= 0.02 ? delay : 0.1
    }
}

private final class DisplayLinkProxy: NSObject {
    weak var target: StreamingGIFUIView?

    init(target: StreamingGIFUIView) {
        self.target = target
    }

    @objc
    @MainActor
    func tick(_ link: CADisplayLink) {
        guard let target else {
            link.invalidate()
            return
        }
        target.handleTick(link)
    }
}
