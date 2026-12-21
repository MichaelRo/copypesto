// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import PestoCoreNetworking

final class XPCMediaHelperClient: MediaFetchBackend, Sendable {
    private static let defaultTimeout: Duration = .seconds(25)

    private struct PreviewOutcome {
        let title: String?
        let siteName: String?
        let image: Data?
        let reply: URLMetadataFetcher.FetchError.Reply
    }

    private struct PictureOutcome {
        let data: Data?
        let reply: URLMetadataFetcher.FetchError.Reply
    }

    private static let unreachable = URLMetadataFetcher.FetchError.transient(.cannotLoadFromNetwork).reply

    private struct SandboxProbeOutcome {
        let canRead: Bool
        let isSandboxed: Bool
    }

    private let channel: XPCHelperChannel<any MediaHelperXPCProtocol>

    init(
        serviceName: String = AppIdentity.mediaHelperBundleID,
        maxConcurrent: Int = 3,
        requestTimeout: Duration = defaultTimeout,
        connectionFactory: (@Sendable () -> any XPCConnectionHandle)? = nil
    ) {
        let factory = connectionFactory ?? {
            LiveXPCConnection(serviceName: serviceName, protocol: (any MediaHelperXPCProtocol).self)
        }
        channel = XPCHelperChannel(
            label: "PestoMediaHelper",
            category: "XPCMediaHelper",
            maxConcurrent: maxConcurrent,
            requestTimeout: requestTimeout,
            connectionFactory: factory
        )
    }

    func fetchLinkPreview(url: URL) async throws -> URLPreviewResult {
        let fallback = PreviewOutcome(title: nil, siteName: nil, image: nil, reply: Self.unreachable)
        let outcome = await channel.call(fallback: fallback) { proxy, finish in
            proxy.fetchLinkPreview(urlString: url.absoluteString) { title, siteName, data, kind, status, retryAfter in
                finish(PreviewOutcome(
                    title: title, siteName: siteName, image: data,
                    reply: .init(kind: kind, statusCode: status, retryAfterSeconds: retryAfter)
                ))
            }
        }
        guard !Task.isCancelled else { throw CancellationError() }
        if let failure = URLMetadataFetcher.FetchError(outcome.reply) { throw failure }
        return URLPreviewResult(
            title: outcome.title, ogImageData: outcome.image, faviconData: nil, siteName: outcome.siteName
        )
    }

    func downloadPictureOutcome(
        from url: URL, accept: String
    ) async
    -> Result<Data?, URLMetadataFetcher.FetchError> {
        let fallback = PictureOutcome(data: nil, reply: Self.unreachable)
        let outcome = await channel.call(fallback: fallback) { proxy, finish in
            proxy.downloadPicture(urlString: url.absoluteString, accept: accept) { data, kind, status, retryAfter in
                finish(PictureOutcome(
                    data: data, reply: .init(kind: kind, statusCode: status, retryAfterSeconds: retryAfter)
                ))
            }
        }
        guard !Task.isCancelled else { return .failure(.transient(.cancelled)) }
        return URLMetadataFetcher.FetchError(outcome.reply).map(Result.failure) ?? .success(outcome.data)
    }

    #if DEBUG
    func sandboxSelfTest(probePath: String) async -> (canRead: Bool, isSandboxed: Bool)? {
        let outcome: SandboxProbeOutcome? = await channel.call(fallback: nil) { proxy, finish in
            proxy.sandboxSelfTest(probePath: probePath) { canRead, isSandboxed in
                finish(SandboxProbeOutcome(canRead: canRead, isSandboxed: isSandboxed))
            }
        }
        return outcome.map { ($0.canRead, $0.isSandboxed) }
    }

    func invalidateForTesting() async {
        await channel.invalidateForTesting()
    }
    #endif
}
