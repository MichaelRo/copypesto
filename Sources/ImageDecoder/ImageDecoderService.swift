// SPDX-License-Identifier: MIT
import Darwin
import Foundation
import PestoCore

final class ImageDecoderService: NSObject, ImageDecoderXPCProtocol, NSXPCListenerDelegate, Sendable {
    private static let maxInputBytes = 64 * 1024 * 1024

    func listener(_: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        newConnection.exportedInterface = NSXPCInterface(with: (any ImageDecoderXPCProtocol).self)
        newConnection.exportedObject = self
        newConnection.resume()
        return true
    }

    private static let interactiveQueue = DispatchQueue.global(qos: .userInitiated)
    private static let heavyQueue = DispatchQueue.global(qos: .utility)

    func thumbnailPNG(data: Data, maxPixel: Int, reply: @escaping (Data?) -> Void) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Data?) -> Void).self)
        guard data.count <= Self.maxInputBytes, maxPixel > 0, maxPixel <= 4096 else {
            sendReply(nil)
            return
        }
        Self.interactiveQueue.async {
            autoreleasepool {
                sendReply(ImageDownsampler.thumbnailPNG(from: data, maxPixel: maxPixel))
            }
        }
    }

    func thumbnailJPEG(data: Data, maxPixel: Int, maxBytes: Int, reply: @escaping (Data?) -> Void) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Data?) -> Void).self)
        guard data.count <= Self.maxInputBytes, maxPixel > 0, maxPixel <= 4096,
              maxBytes > 0, maxBytes <= Self.maxInputBytes else
        {
            sendReply(nil)
            return
        }
        Self.interactiveQueue.async {
            autoreleasepool {
                sendReply(ImageDownsampler.thumbnailJPEG(from: data, maxPixel: maxPixel, maxBytes: maxBytes))
            }
        }
    }

    func snapshotThumbnail(
        data: Data, maxPixel: Int, maxBytes: Int, keepsTransparency: Bool, reply: @escaping (Data?) -> Void
    ) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Data?) -> Void).self)
        guard data.count <= Self.maxInputBytes, maxPixel > 0, maxPixel <= 4096,
              maxBytes > 0, maxBytes <= Self.maxInputBytes else
        {
            sendReply(nil)
            return
        }
        Self.interactiveQueue.async {
            autoreleasepool {
                sendReply(ImageDownsampler.snapshotThumbnail(
                    from: data, maxPixel: maxPixel, maxBytes: maxBytes, keepsTransparency: keepsTransparency
                ))
            }
        }
    }

    func animatedGIF(data: Data, maxPixel: Int, maxFrames: Int, reply: @escaping (Data?) -> Void) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Data?) -> Void).self)
        guard data.count <= Self.maxInputBytes, maxPixel > 0, maxPixel <= 4096, maxFrames > 0, maxFrames <= 200 else {
            sendReply(nil)
            return
        }
        Self.interactiveQueue.async {
            autoreleasepool {
                sendReply(ImageDownsampler.animatedGIF(from: data, maxPixel: maxPixel, maxFrames: maxFrames))
            }
        }
    }

    func boundedAnimatedGIF(data: Data, maxBytes: Int, tiers: [Int], reply: @escaping (Data?) -> Void) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Data?) -> Void).self)
        guard data.count <= Self.maxInputBytes,
              maxBytes > 0, maxBytes <= Self.maxInputBytes,
              tiers.count >= 2, tiers.count <= 12, tiers.count.isMultiple(of: 2) else
        {
            sendReply(nil)
            return
        }
        var pairs: [(maxPixel: Int, maxFrames: Int)] = []
        pairs.reserveCapacity(tiers.count / 2)
        for index in stride(from: 0, to: tiers.count, by: 2) {
            let maxPixel = tiers[index]
            let maxFrames = tiers[index + 1]
            guard maxPixel > 0, maxPixel <= 4096, maxFrames > 0, maxFrames <= 200 else {
                sendReply(nil)
                return
            }
            pairs.append((maxPixel, maxFrames))
        }
        let validatedTiers = pairs
        Self.interactiveQueue.async {
            autoreleasepool {
                sendReply(ImageDownsampler.boundedAnimatedGIF(from: data, maxBytes: maxBytes, tiers: validatedTiers))
            }
        }
    }

    func svgThumbnailPNG(data: Data, maxPixel: Int, reply: @escaping (Data?) -> Void) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Data?) -> Void).self)
        guard data.count <= Self.maxInputBytes, maxPixel > 0 else {
            sendReply(nil)
            return
        }
        Task { @MainActor in
            autoreleasepool {
                guard data.count <= SVGThumbnail.maxBytes, maxPixel <= SVGThumbnail.maxPixel else {
                    sendReply(nil)
                    return
                }
                sendReply(SVGThumbnail.png(from: data, maxPixel: maxPixel))
            }
        }
    }

    func pixelDimensions(data: Data, reply: @escaping (Int, Int, Bool) -> Void) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Int, Int, Bool) -> Void).self)
        guard data.count <= Self.maxInputBytes else {
            sendReply(0, 0, false)
            return
        }
        Self.interactiveQueue.async {
            autoreleasepool {
                guard let dims = ImageDownsampler.pixelDimensions(of: data) else {
                    sendReply(0, 0, false)
                    return
                }
                sendReply(dims.width, dims.height, true)
            }
        }
    }

    func opensAsPDF(data: Data, maxBytes: Int, reply: @escaping (Bool) -> Void) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Bool) -> Void).self)
        let limit = min(max(0, maxBytes), ImageDownsampler.maxPDFBytes)
        guard data.count <= limit else {
            sendReply(false)
            return
        }
        Self.interactiveQueue.async {
            autoreleasepool {
                sendReply(ImageDownsampler.opensAsPDF(data, maxBytes: limit))
            }
        }
    }

    func boundedPNG(data: Data, maxPixel: Int, reply: @escaping (Data?) -> Void) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Data?) -> Void).self)
        guard data.count <= Self.maxInputBytes, maxPixel >= 0, maxPixel <= 8192 else {
            sendReply(nil)
            return
        }
        // Run off the serial XPC connection queue so a large re-encode never stalls thumbnails or probes.
        Self.heavyQueue.async {
            autoreleasepool {
                sendReply(ImageDownsampler.boundedPNG(from: data, maxPixel: maxPixel))
            }
        }
    }

    func pictureSignals(data: Data, reply: @escaping (Bool, String?, Bool, Int) -> Void) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Bool, String?, Bool, Int) -> Void).self)
        guard data.count <= Self.maxInputBytes else {
            sendReply(false, nil, false, -1)
            return
        }
        Self.interactiveQueue.async {
            autoreleasepool {
                guard let signals = PictureSignalReader.read(imageData: data) else {
                    sendReply(false, nil, false, -1)
                    return
                }
                let lightTriState: Int = switch signals.isPredominantlyLight {
                case true: 1
                case false: 0
                case nil: -1
                }
                sendReply(true, signals.kind?.rawValue, signals.hasTransparency, lightTriState)
            }
        }
    }

    func screeningFrames(data: Data, maxPixel: Int, maxFrames: Int, reply: @escaping (Data?) -> Void) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Data?) -> Void).self)
        guard data.count <= Self.maxInputBytes, maxPixel > 0, maxPixel <= 2048, maxFrames > 0, maxFrames <= 60 else {
            sendReply(nil)
            return
        }
        Self.heavyQueue.async {
            autoreleasepool {
                guard let frames = ImageDownsampler.screeningFrames(
                    from: data, maxPixel: maxPixel, maxFrames: maxFrames
                ) else {
                    sendReply(nil)
                    return
                }
                var packed = Data()
                var count = UInt32(frames.count).bigEndian
                packed.append(Data(bytes: &count, count: 4))
                for frame in frames {
                    var length = UInt32(frame.count).bigEndian
                    packed.append(Data(bytes: &length, count: 4))
                    packed.append(frame)
                }
                sendReply(packed.count <= Self.maxInputBytes ? packed : nil)
            }
        }
    }

    func ingestProbe(data: Data, readingSignals: Bool, reply: @escaping (Data?) -> Void) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Data?) -> Void).self)
        guard data.count <= Self.maxInputBytes else {
            sendReply(nil)
            return
        }
        Self.interactiveQueue.async {
            autoreleasepool {
                let probe = PictureFingerprint.ingestProbeInProcess(from: data, readingSignals: readingSignals)
                sendReply(try? JSONEncoder().encode(probe))
            }
        }
    }

    func dragExportPicture(
        data: Data, storedUTI: String, stripMetadata: Bool, reply: @escaping (Data?, String?) -> Void
    ) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Data?, String?) -> Void).self)
        guard data.count <= Self.maxInputBytes else {
            sendReply(nil, nil)
            return
        }
        Self.heavyQueue.async {
            autoreleasepool {
                guard let result = ImageDownsampler.dragExportPicture(
                    from: data, storedUTI: storedUTI, stripMetadata: stripMetadata
                ) else {
                    sendReply(nil, nil)
                    return
                }
                sendReply(result.data, result.uti)
            }
        }
    }

    #if DEBUG
    func sandboxSelfTest(probePath: String, reply: @escaping (Bool, Bool, Bool) -> Void) {
        let canRead = FileManager.default.isReadableFile(atPath: probePath)
        let isSandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
        var canOpenNetwork = false
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        if fd >= 0 {
            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = in_port_t(443).bigEndian
            addr.sin_addr.s_addr = inet_addr("1.1.1.1")
            let result = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            canOpenNetwork = (result == 0)
            Darwin.close(fd)
        }
        reply(canRead, isSandboxed, canOpenNetwork)
    }
    #endif
}
