// SPDX-License-Identifier: MIT
import ImageIO
import SwiftUI
import UIKit

/// Streams one decoded GIF frame at a time via a background `FrameDecoder` actor + `.default`-mode `CADisplayLink`
/// (pausing automatically while the keyboard shelf scrolls, capped at 8–24 fps) so keyboard extensions stay smooth and
/// well inside their ~48–60 MB RAM limit (K3).
public struct StreamingGIFView: UIViewRepresentable {
    public let data: Data

    public init(data: Data) {
        self.data = data
    }

    public func makeUIView(context _: Context) -> StreamingGIFUIView {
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

    public func updateUIView(_ view: StreamingGIFUIView, context _: Context) {
        view.configure(with: data)
    }

    public static func dismantleUIView(_ view: StreamingGIFUIView, coordinator _: ()) {
        view.stopStreaming()
    }
}

private actor GIFFrameDecoder {
    struct LoadedGIF {
        let frameCount: Int
        let firstFrame: UIImage?
        let delays: [CFTimeInterval]
        let generation: Int
    }

    private static let maxPixel = 180
    private var source: CGImageSource?
    private var frameCount = 0
    private var delays: [CFTimeInterval] = []
    private var generation = 0
    private var latestToken = 0

    func load(data: Data, token: Int) -> LoadedGIF {
        guard token >= latestToken else {
            return LoadedGIF(frameCount: 0, firstFrame: nil, delays: [], generation: generation)
        }
        latestToken = token
        generation &+= 1
        let activeGen = generation
        guard let imageSource = CGImageSourceCreateWithData(
            data as CFData,
            [kCGImageSourceShouldCache: false] as CFDictionary
        ) else {
            source = nil
            frameCount = 0
            delays = []
            return LoadedGIF(frameCount: 0, firstFrame: nil, delays: [], generation: activeGen)
        }
        let count = CGImageSourceGetCount(imageSource)
        guard count > 0, count <= 2000 else {
            source = nil
            frameCount = 0
            delays = []
            return LoadedGIF(frameCount: 0, firstFrame: nil, delays: [], generation: activeGen)
        }
        source = imageSource
        frameCount = count
        var computedDelays: [CFTimeInterval] = []
        computedDelays.reserveCapacity(count)
        for index in 0..<count {
            computedDelays.append(Self.frameDelay(at: index, from: imageSource))
        }
        delays = computedDelays
        let first = Self.decodeFrame(at: 0, from: imageSource)
        return LoadedGIF(frameCount: count, firstFrame: first, delays: computedDelays, generation: activeGen)
    }

    func decode(index: Int, expectedGeneration: Int) -> UIImage? {
        guard expectedGeneration == generation, let source, index >= 0, index < frameCount else { return nil }
        return Self.decodeFrame(at: index, from: source)
    }

    func reset(ifTokenAtMost token: Int) {
        guard token >= latestToken else { return }
        latestToken = token
        generation &+= 1
        source = nil
        frameCount = 0
        delays = []
    }

    private static func decodeFrame(at index: Int, from source: CGImageSource) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
            return nil
        }
        let raw = UIImage(cgImage: cgImage)
        return raw.preparingForDisplay() ?? raw
    }

    private static func frameDelay(at index: Int, from source: CGImageSource) -> CFTimeInterval {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] else { return 0.1 }
        let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double
        let clamped = gif[kCGImagePropertyGIFDelayTime] as? Double
        let delay = unclamped ?? clamped ?? 0.1
        return delay >= 0.02 ? delay : 0.1
    }
}

public final class StreamingGIFUIView: UIImageView {
    private let decoder = GIFFrameDecoder()
    private var currentData: Data?
    private var frameCount = 0
    private var delays: [CFTimeInterval] = []
    private var decoderGeneration = 0
    private var configToken = 0
    private var currentFrameIndex = 0
    private var nextFrameTimestamp: CFTimeInterval = 0
    private var displayLink: CADisplayLink?
    private var isObservingLifecycle = false
    private var loadTask: Task<Void, Never>?
    private var decodeTask: Task<Void, Never>?
    private var isDecodingNext = false

    override public func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            if isObservingLifecycle {
                NotificationCenter.default.removeObserver(
                    self,
                    name: UIApplication.didBecomeActiveNotification,
                    object: nil
                )
                NotificationCenter.default.removeObserver(
                    self, name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil
                )
                isObservingLifecycle = false
            }
            displayLink?.invalidate()
            displayLink = nil
            decodeTask?.cancel()
            decodeTask = nil
            isDecodingNext = false
        } else if !isObservingLifecycle {
            isObservingLifecycle = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleLifecycleChange),
                name: UIApplication.didBecomeActiveNotification,
                object: nil
            )
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleLifecycleChange),
                name: UIAccessibility.reduceMotionStatusDidChangeNotification,
                object: nil
            )
        }
    }

    @objc
    private func handleLifecycleChange() {
        updateDisplayLink()
    }

    public func configure(with data: Data) {
        guard currentData != data else {
            updateDisplayLink()
            return
        }
        stopStreaming(resetDecoder: false)
        currentData = data
        configToken &+= 1
        let expectedToken = configToken
        let decoder = decoder
        loadTask = Task { [weak self] in
            let loaded = await decoder.load(data: data, token: expectedToken)
            guard !Task.isCancelled, let self, self.configToken == expectedToken else { return }
            self.frameCount = loaded.frameCount
            self.delays = loaded.delays
            self.decoderGeneration = loaded.generation
            self.currentFrameIndex = 0
            self.nextFrameTimestamp = 0
            self.image = loaded.firstFrame
            self.updateDisplayLink()
        }
    }

    public func stopStreaming(resetDecoder: Bool = true) {
        configToken &+= 1
        let token = configToken
        displayLink?.invalidate()
        displayLink = nil
        loadTask?.cancel()
        loadTask = nil
        decodeTask?.cancel()
        decodeTask = nil
        isDecodingNext = false
        frameCount = 0
        delays = []
        currentData = nil
        image = nil
        if resetDecoder {
            let decoder = decoder
            Task { await decoder.reset(ifTokenAtMost: token) }
        }
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        updateDisplayLink()
    }

    override public func didMoveToSuperview() {
        super.didMoveToSuperview()
        updateDisplayLink()
    }

    private func updateDisplayLink() {
        let shouldAnimate = window != nil
            && frameCount > 1
            && !delays.isEmpty
            && !UIAccessibility.isReduceMotionEnabled
        if shouldAnimate {
            guard displayLink == nil else { return }
            let link = CADisplayLink(
                target: DisplayLinkProxy(target: self),
                selector: #selector(DisplayLinkProxy.tick(_:))
            )
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 24, preferred: 15)
            // `.default` mode pauses GIF decoding while the horizontal shelf is actively scrolling (K3).
            link.add(to: .main, forMode: .default)
            displayLink = link
        } else {
            displayLink?.invalidate()
            displayLink = nil
        }
    }

    @objc
    fileprivate func handleTick(_ link: CADisplayLink) {
        guard frameCount > 1, !delays.isEmpty, window != nil else {
            updateDisplayLink()
            return
        }
        if nextFrameTimestamp == 0 {
            nextFrameTimestamp = link.timestamp + delays[currentFrameIndex]
            return
        }
        guard link.timestamp >= nextFrameTimestamp, !isDecodingNext else { return }
        let nextIndex = (currentFrameIndex + 1) % frameCount
        let expectedToken = configToken
        let expectedGen = decoderGeneration
        let decoder = decoder
        isDecodingNext = true
        decodeTask = Task { [weak self] in
            let frame = await decoder.decode(index: nextIndex, expectedGeneration: expectedGen)
            guard let self, self.configToken == expectedToken else { return }
            self.isDecodingNext = false
            guard !Task.isCancelled, self.window != nil else { return }
            if let frame {
                self.currentFrameIndex = nextIndex
                self.image = frame
            }
            if nextIndex < self.delays.count {
                self.nextFrameTimestamp = CACurrentMediaTime() + self.delays[nextIndex]
            }
        }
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
