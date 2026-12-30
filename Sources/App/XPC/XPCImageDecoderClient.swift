// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

final class XPCImageDecoderClient: MediaDecodeBackend, Sendable {
    private static let defaultTimeout: Duration = .seconds(12)

    private struct DimensionsOutcome {
        let width: Int
        let height: Int
        let ok: Bool
    }

    private struct SignalsOutcome {
        let ok: Bool
        let kindRaw: String?
        let hasTransparency: Bool
        let lightTriState: Int
    }

    private struct DragExportOutcome {
        let data: Data?
        let uti: String?
    }

    struct SandboxProbeOutcome {
        let canRead: Bool
        let isSandboxed: Bool
        let canOpenNetwork: Bool
    }

    private let channel: XPCHelperChannel<any ImageDecoderXPCProtocol>

    init(
        serviceName: String = AppIdentity.imageDecoderBundleID,
        maxConcurrent: Int = 3,
        requestTimeout: Duration = defaultTimeout,
        connectionFactory: (@Sendable () -> any XPCConnectionHandle)? = nil
    ) {
        let factory = connectionFactory ?? {
            LiveXPCConnection(serviceName: serviceName, protocol: (any ImageDecoderXPCProtocol).self)
        }
        channel = XPCHelperChannel(
            label: "PestoImageDecoder",
            category: "XPCImageDecoder",
            maxConcurrent: maxConcurrent,
            requestTimeout: requestTimeout,
            connectionFactory: factory
        )
    }

    func thumbnailPNG(from data: Data, maxPixel: Int) async -> Data? {
        await channel.call(fallback: nil) { proxy, finish in
            proxy.thumbnailPNG(data: data, maxPixel: maxPixel) { finish($0) }
        }
    }

    func thumbnailJPEG(from data: Data, maxPixel: Int, maxBytes: Int) async -> Data? {
        await channel.call(fallback: nil) { proxy, finish in
            proxy.thumbnailJPEG(data: data, maxPixel: maxPixel, maxBytes: maxBytes) { finish($0) }
        }
    }

    func snapshotThumbnail(
        from data: Data, maxPixel: Int, maxBytes: Int, keepsTransparency: Bool
    ) async
    -> Data? {
        await channel.call(fallback: nil) { proxy, finish in
            proxy.snapshotThumbnail(
                data: data, maxPixel: maxPixel, maxBytes: maxBytes, keepsTransparency: keepsTransparency
            ) { finish($0) }
        }
    }

    func animatedGIF(from data: Data, maxPixel: Int, maxFrames: Int) async -> Data? {
        await channel.call(fallback: nil) { proxy, finish in
            proxy.animatedGIF(data: data, maxPixel: maxPixel, maxFrames: maxFrames) { finish($0) }
        }
    }

    func boundedAnimatedGIF(
        from data: Data, maxBytes: Int, tiers: [(maxPixel: Int, maxFrames: Int)]
    ) async
    -> Data? {
        guard maxBytes > 0, !tiers.isEmpty else { return nil }
        let flattened = tiers.flatMap { [$0.maxPixel, $0.maxFrames] }
        return await channel.call(fallback: nil) { proxy, finish in
            proxy.boundedAnimatedGIF(data: data, maxBytes: maxBytes, tiers: flattened) { finish($0) }
        }
    }

    func svgThumbnailPNG(from data: Data, maxPixel: Int) async -> Data? {
        await channel.call(fallback: nil) { proxy, finish in
            proxy.svgThumbnailPNG(data: data, maxPixel: maxPixel) { finish($0) }
        }
    }

    func pixelDimensions(of data: Data) async -> (width: Int, height: Int)? {
        let result = await channel.call(fallback: DimensionsOutcome(width: 0, height: 0, ok: false)) { proxy, finish in
            proxy.pixelDimensions(data: data) { width, height, ok in
                finish(DimensionsOutcome(width: width, height: height, ok: ok))
            }
        }
        return result.ok ? (result.width, result.height) : nil
    }

    func opensAsPDF(_ data: Data, maxBytes: Int) async -> Bool {
        await channel.call(fallback: false) { proxy, finish in
            proxy.opensAsPDF(data: data, maxBytes: maxBytes) { finish($0) }
        }
    }

    func boundedPNG(from data: Data, maxPixel: Int) async -> Data? {
        await channel.call(fallback: nil) { proxy, finish in
            proxy.boundedPNG(data: data, maxPixel: maxPixel) { finish($0) }
        }
    }

    func pictureSignals(from data: Data) async -> PictureSignals? {
        let fallback = SignalsOutcome(ok: false, kindRaw: nil, hasTransparency: false, lightTriState: -1)
        let result = await channel.call(fallback: fallback) { proxy, finish in
            proxy.pictureSignals(data: data) { ok, kindRaw, hasTransparency, lightTriState in
                finish(SignalsOutcome(
                    ok: ok, kindRaw: kindRaw, hasTransparency: hasTransparency, lightTriState: lightTriState
                ))
            }
        }
        guard result.ok else { return nil }
        let isLight: Bool? = switch result.lightTriState {
        case 1: true
        case 0: false
        default: nil
        }
        return PictureSignals(
            kind: result.kindRaw.flatMap(PictureSignals.Kind.init(rawValue:)),
            hasTransparency: result.hasTransparency,
            isPredominantlyLight: isLight
        )
    }

    func screeningFrames(from data: Data, maxPixel: Int, maxFrames: Int) async -> [Data]? {
        guard let packed: Data = await channel.call(fallback: nil, invoke: { proxy, finish in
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
        guard let encoded: Data = await channel.call(fallback: nil, invoke: { proxy, finish in
            proxy.ingestProbe(data: data, readingSignals: readingSignals) { finish($0) }
        }) else { return nil }
        return try? JSONDecoder().decode(MediaIngestProbe.self, from: encoded)
    }

    func dragExportPicture(
        from data: Data, storedUTI: String, stripMetadata: Bool
    ) async
    -> (data: Data, uti: String)? {
        guard stripMetadata else {
            return (data, ImageDownsampler.dragExportFileUTI(storedUTI: storedUTI, stripMetadata: false))
        }
        let outcome = await channel.call(fallback: DragExportOutcome(data: nil, uti: nil)) { proxy, finish in
            proxy.dragExportPicture(data: data, storedUTI: storedUTI, stripMetadata: true) { outData, outUTI in
                finish(DragExportOutcome(data: outData, uti: outUTI))
            }
        }
        guard let outData = outcome.data, let outUTI = outcome.uti else { return nil }
        return (outData, outUTI)
    }

    #if DEBUG
    func sandboxSelfTest(probePath: String) async -> SandboxProbeOutcome? {
        await channel.call(fallback: nil) { proxy, finish in
            proxy.sandboxSelfTest(probePath: probePath) { canRead, isSandboxed, canOpenNetwork in
                finish(SandboxProbeOutcome(
                    canRead: canRead, isSandboxed: isSandboxed, canOpenNetwork: canOpenNetwork
                ))
            }
        }
    }

    func invalidateForTesting() async {
        await channel.invalidateForTesting()
    }
    #endif
}
