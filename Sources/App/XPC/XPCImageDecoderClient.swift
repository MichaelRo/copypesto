// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore
import Synchronization

actor XPCImageDecoderClient: MediaDecodeBackend {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "XPCImageDecoder")
    private static let requestTimeout: Duration = .seconds(12)

    private struct DimensionsOutcome {
        let width: Int
        let height: Int
        let ok: Bool
    }

    private struct SignalsOutcome {
        let ok: Bool
        let kindRaw: String?
        let hasTransparency: Bool
    }

    struct SandboxProbeOutcome {
        let canRead: Bool
        let isSandboxed: Bool
        let canOpenNetwork: Bool
    }

    private let serviceName: String
    private var connection: NSXPCConnection?
    private var connectionToken = UUID()

    init(serviceName: String = AppIdentity.imageDecoderBundleID) {
        self.serviceName = serviceName
    }

    func thumbnailPNG(from data: Data, maxPixel: Int) async -> Data? {
        await call(fallback: nil) { proxy, finish in
            proxy.thumbnailPNG(data: data, maxPixel: maxPixel) { finish($0) }
        }
    }

    func thumbnailJPEG(from data: Data, maxPixel: Int, maxBytes: Int) async -> Data? {
        await call(fallback: nil) { proxy, finish in
            proxy.thumbnailJPEG(data: data, maxPixel: maxPixel, maxBytes: maxBytes) { finish($0) }
        }
    }

    func snapshotThumbnail(
        from data: Data, maxPixel: Int, maxBytes: Int, keepsTransparency: Bool
    ) async
    -> Data? {
        await call(fallback: nil) { proxy, finish in
            proxy.snapshotThumbnail(
                data: data, maxPixel: maxPixel, maxBytes: maxBytes, keepsTransparency: keepsTransparency
            ) { finish($0) }
        }
    }

    func animatedGIF(from data: Data, maxPixel: Int, maxFrames: Int) async -> Data? {
        await call(fallback: nil) { proxy, finish in
            proxy.animatedGIF(data: data, maxPixel: maxPixel, maxFrames: maxFrames) { finish($0) }
        }
    }

    func svgThumbnailPNG(from data: Data, maxPixel: Int) async -> Data? {
        await call(fallback: nil) { proxy, finish in
            proxy.svgThumbnailPNG(data: data, maxPixel: maxPixel) { finish($0) }
        }
    }

    func pixelDimensions(of data: Data) async -> (width: Int, height: Int)? {
        let result = await call(fallback: DimensionsOutcome(width: 0, height: 0, ok: false)) { proxy, finish in
            proxy.pixelDimensions(data: data) { width, height, ok in
                finish(DimensionsOutcome(width: width, height: height, ok: ok))
            }
        }
        return result.ok ? (result.width, result.height) : nil
    }

    func opensAsPDF(_ data: Data, maxBytes: Int) async -> Bool {
        await call(fallback: false) { proxy, finish in
            proxy.opensAsPDF(data: data, maxBytes: maxBytes) { finish($0) }
        }
    }

    func boundedPNG(from data: Data, maxPixel: Int) async -> Data? {
        await call(fallback: nil) { proxy, finish in
            proxy.boundedPNG(data: data, maxPixel: maxPixel) { finish($0) }
        }
    }

    func pictureSignals(from data: Data) async -> PictureSignals? {
        let fallback = SignalsOutcome(ok: false, kindRaw: nil, hasTransparency: false)
        let result = await call(fallback: fallback) { proxy, finish in
            proxy.pictureSignals(data: data) { ok, kindRaw, hasTransparency in
                finish(SignalsOutcome(ok: ok, kindRaw: kindRaw, hasTransparency: hasTransparency))
            }
        }
        guard result.ok else { return nil }
        return PictureSignals(
            kind: result.kindRaw.flatMap(PictureSignals.Kind.init(rawValue:)),
            hasTransparency: result.hasTransparency
        )
    }

    func screeningFrames(from data: Data, maxPixel: Int, maxFrames: Int) async -> [Data]? {
        guard let packed: Data = await call(fallback: nil, invoke: { proxy, finish in
            proxy.screeningFrames(data: data, maxPixel: maxPixel, maxFrames: maxFrames) { finish($0) }
        }) else { return nil }
        return Self.unpackFrames(packed, maxFrames: maxFrames)
    }

    private static func unpackFrames(_ packed: Data, maxFrames: Int) -> [Data]? {
        guard packed.count >= 4 else { return nil }
        let count = packed.prefix(4).withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self).bigEndian) }
        guard (1...maxFrames).contains(count) else { return nil }
        var offset = 4
        var frames: [Data] = []
        frames.reserveCapacity(count)
        for _ in 0..<count {
            guard offset + 4 <= packed.count else { return nil }
            let length = packed[offset..<(offset + 4)].withUnsafeBytes {
                Int($0.loadUnaligned(as: UInt32.self).bigEndian)
            }
            offset += 4
            guard length >= 0, offset + length <= packed.count else { return nil }
            frames.append(Data(packed[offset..<(offset + length)]))
            offset += length
        }
        return offset == packed.count ? frames : nil
    }

    func ingestProbe(from data: Data, readingSignals: Bool) async -> MediaIngestProbe? {
        guard let encoded: Data = await call(fallback: nil, invoke: { proxy, finish in
            proxy.ingestProbe(data: data, readingSignals: readingSignals) { finish($0) }
        }) else { return nil }
        return try? JSONDecoder().decode(MediaIngestProbe.self, from: encoded)
    }

    #if DEBUG
    func sandboxSelfTest(probePath: String) async -> SandboxProbeOutcome? {
        await call(fallback: nil) { proxy, finish in
            proxy.sandboxSelfTest(probePath: probePath) { canRead, isSandboxed, canOpenNetwork in
                finish(SandboxProbeOutcome(
                    canRead: canRead, isSandboxed: isSandboxed, canOpenNetwork: canOpenNetwork
                ))
            }
        }
    }

    func invalidateForTesting() {
        connection?.invalidate()
        connection = nil
        connectionToken = UUID()
    }
    #endif

    private func activeConnection() -> (connection: NSXPCConnection, token: UUID) {
        if let connection {
            return (connection, connectionToken)
        }
        let token = UUID()
        let conn = NSXPCConnection(serviceName: serviceName)
        conn.remoteObjectInterface = NSXPCInterface(with: (any ImageDecoderXPCProtocol).self)
        conn.interruptionHandler = { [weak self] in
            Self.logger.warning("PestoImageDecoder interrupted; dropping connection")
            Task { await self?.dropConnection(matching: token) }
        }
        conn.invalidationHandler = { [weak self] in
            Self.logger.warning("PestoImageDecoder invalidated")
            Task { await self?.dropConnection(matching: token) }
        }
        conn.resume()
        connection = conn
        connectionToken = token
        return (conn, token)
    }

    private func dropConnection(matching token: UUID) {
        guard connectionToken == token else { return }
        connection = nil
        connectionToken = UUID()
    }

    private func invalidateConnection(matching token: UUID) {
        guard connectionToken == token else { return }
        connection?.invalidate()
        connection = nil
        connectionToken = UUID()
    }

    private func call<T: Sendable>(
        fallback: T,
        invoke: @escaping @Sendable (any ImageDecoderXPCProtocol, @escaping @Sendable (T) -> Void) -> Void
    ) async
    -> T {
        let (conn, token) = activeConnection()
        return await withCheckedContinuation { continuation in
            let gate = Mutex<CheckedContinuation<T, Never>?>(continuation)
            let finish: @Sendable (T) -> Void = { value in
                let pending = gate.withLock { current -> CheckedContinuation<T, Never>? in
                    let next = current
                    current = nil
                    return next
                }
                pending?.resume(returning: value)
            }

            let timeout = Task { [weak self] in
                try? await Task.sleep(for: Self.requestTimeout)
                guard !Task.isCancelled else { return }
                Self.logger.error("PestoImageDecoder request timed out; invalidating helper")
                await self?.invalidateConnection(matching: token)
                finish(fallback)
            }

            let wrappedFinish: @Sendable (T) -> Void = { value in
                timeout.cancel()
                finish(value)
            }

            guard let proxy = conn.remoteObjectProxyWithErrorHandler({ error in
                Self.logger.error("PestoImageDecoder XPC error: \(error.localizedDescription, privacy: .public)")
                wrappedFinish(fallback)
            }) as? any ImageDecoderXPCProtocol else {
                wrappedFinish(fallback)
                return
            }
            invoke(proxy, wrappedFinish)
        }
    }
}
