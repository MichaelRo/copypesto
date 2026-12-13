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

    func thumbnailPNG(data: Data, maxPixel: Int, reply: @escaping (Data?) -> Void) {
        guard data.count <= Self.maxInputBytes, maxPixel > 0, maxPixel <= 4096 else {
            reply(nil)
            return
        }
        reply(ImageDownsampler.thumbnailPNG(from: data, maxPixel: maxPixel))
    }

    func thumbnailJPEG(data: Data, maxPixel: Int, maxBytes: Int, reply: @escaping (Data?) -> Void) {
        guard data.count <= Self.maxInputBytes, maxPixel > 0, maxPixel <= 4096,
              maxBytes > 0, maxBytes <= Self.maxInputBytes else
        {
            reply(nil)
            return
        }
        reply(ImageDownsampler.thumbnailJPEG(from: data, maxPixel: maxPixel, maxBytes: maxBytes))
    }

    func snapshotThumbnail(
        data: Data, maxPixel: Int, maxBytes: Int, keepsTransparency: Bool, reply: @escaping (Data?) -> Void
    ) {
        guard data.count <= Self.maxInputBytes, maxPixel > 0, maxPixel <= 4096,
              maxBytes > 0, maxBytes <= Self.maxInputBytes else
        {
            reply(nil)
            return
        }
        reply(ImageDownsampler.snapshotThumbnail(
            from: data, maxPixel: maxPixel, maxBytes: maxBytes, keepsTransparency: keepsTransparency
        ))
    }

    func animatedGIF(data: Data, maxPixel: Int, maxFrames: Int, reply: @escaping (Data?) -> Void) {
        guard data.count <= Self.maxInputBytes, maxPixel > 0, maxPixel <= 4096, maxFrames > 0, maxFrames <= 200 else {
            reply(nil)
            return
        }
        reply(ImageDownsampler.animatedGIF(from: data, maxPixel: maxPixel, maxFrames: maxFrames))
    }

    func svgThumbnailPNG(data: Data, maxPixel: Int, reply: @escaping (Data?) -> Void) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Data?) -> Void).self)
        guard data.count <= Self.maxInputBytes, maxPixel > 0 else {
            sendReply(nil)
            return
        }
        Task { @MainActor in
            guard data.count <= SVGThumbnail.maxBytes, maxPixel <= SVGThumbnail.maxPixel else {
                sendReply(nil)
                return
            }
            sendReply(SVGThumbnail.png(from: data, maxPixel: maxPixel))
        }
    }

    func pixelDimensions(data: Data, reply: @escaping (Int, Int, Bool) -> Void) {
        guard data.count <= Self.maxInputBytes,
              let dims = ImageDownsampler.pixelDimensions(of: data) else
        {
            reply(0, 0, false)
            return
        }
        reply(dims.width, dims.height, true)
    }

    func opensAsPDF(data: Data, maxBytes: Int, reply: @escaping (Bool) -> Void) {
        let limit = min(max(0, maxBytes), ImageDownsampler.maxPDFBytes)
        guard data.count <= limit else {
            reply(false)
            return
        }
        reply(ImageDownsampler.opensAsPDF(data, maxBytes: limit))
    }

    func boundedPNG(data: Data, maxPixel: Int, reply: @escaping (Data?) -> Void) {
        guard data.count <= Self.maxInputBytes, maxPixel >= 0, maxPixel <= 8192 else {
            reply(nil)
            return
        }
        reply(ImageDownsampler.boundedPNG(from: data, maxPixel: maxPixel))
    }

    func pictureSignals(data: Data, reply: @escaping (Bool, String?, Bool) -> Void) {
        guard data.count <= Self.maxInputBytes,
              let signals = PictureSignalReader.read(imageData: data) else
        {
            reply(false, nil, false)
            return
        }
        reply(true, signals.kind?.rawValue, signals.hasTransparency)
    }

    func screeningFrames(data: Data, maxPixel: Int, maxFrames: Int, reply: @escaping (Data?) -> Void) {
        guard data.count <= Self.maxInputBytes, maxPixel > 0, maxPixel <= 2048, maxFrames > 0, maxFrames <= 60,
              let frames = ImageDownsampler.screeningFrames(from: data, maxPixel: maxPixel, maxFrames: maxFrames) else
        {
            reply(nil)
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
        reply(packed.count <= Self.maxInputBytes ? packed : nil)
    }

    func ingestProbe(data: Data, readingSignals: Bool, reply: @escaping (Data?) -> Void) {
        guard data.count <= Self.maxInputBytes else {
            reply(nil)
            return
        }
        let probe = PictureFingerprint.ingestProbeInProcess(from: data, readingSignals: readingSignals)
        reply(try? JSONEncoder().encode(probe))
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
