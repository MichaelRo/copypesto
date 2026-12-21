// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore
import PestoCoreNetworking

private struct FailingMediaFetchBackend: MediaFetchBackend {
    func fetchLinkPreview(url _: URL) async throws -> URLPreviewResult {
        throw URLError(.cannotLoadFromNetwork)
    }

    func downloadPictureOutcome(
        from _: URL, accept _: String
    ) async
    -> Result<Data?, URLMetadataFetcher.FetchError> {
        .success(nil)
    }
}

private struct FailingMediaDecodeBackend: MediaDecodeBackend {
    func thumbnailPNG(from _: Data, maxPixel _: Int) async -> Data? {
        nil
    }

    func thumbnailJPEG(from _: Data, maxPixel _: Int, maxBytes _: Int) async -> Data? {
        nil
    }

    func snapshotThumbnail(
        from _: Data, maxPixel _: Int, maxBytes _: Int, keepsTransparency _: Bool
    ) async
    -> Data? {
        nil
    }

    func animatedGIF(from _: Data, maxPixel _: Int, maxFrames _: Int) async -> Data? {
        nil
    }

    func svgThumbnailPNG(from _: Data, maxPixel _: Int) async -> Data? {
        nil
    }

    func pixelDimensions(of _: Data) async -> (width: Int, height: Int)? {
        nil
    }

    func opensAsPDF(_: Data, maxBytes _: Int) async -> Bool {
        false
    }

    func boundedPNG(from _: Data, maxPixel _: Int) async -> Data? {
        nil
    }

    func pictureSignals(from _: Data) async -> PictureSignals? {
        nil
    }

    func screeningFrames(from _: Data, maxPixel _: Int, maxFrames _: Int) async -> [Data]? {
        nil
    }

    func ingestProbe(from _: Data, readingSignals _: Bool) async -> MediaIngestProbe? {
        nil
    }
}

extension AppDelegate {
    private static let xpcLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "XPCBootstrap")

    func installMediaXPCBackendsIfBundled() {
        let isBundledApp = Bundle.main.bundleURL.pathExtension == "app"
        let xpcDir = Bundle.main.bundleURL.appendingPathComponent("Contents/XPCServices")
        if FileManager.default.fileExists(
            atPath: xpcDir.appendingPathComponent("PestoMediaHelper.xpc").path
        ) {
            MediaFetching.install(XPCMediaHelperClient())
        } else if isBundledApp {
            Self.xpcLogger.fault("PestoMediaHelper.xpc missing from app bundle; failing closed")
            MediaFetching.install(FailingMediaFetchBackend())
        }
        if FileManager.default.fileExists(
            atPath: xpcDir.appendingPathComponent("PestoImageDecoder.xpc").path
        ) {
            MediaDecoding.install(XPCImageDecoderClient())
        } else if isBundledApp {
            Self.xpcLogger.fault("PestoImageDecoder.xpc missing from app bundle; failing closed")
            MediaDecoding.install(FailingMediaDecodeBackend())
        }
    }
}
