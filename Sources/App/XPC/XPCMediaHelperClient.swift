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
        let failureKind: Int
        let statusCode: Int
        let retryAfterSeconds: Double
    }

    private struct PictureOutcome {
        let data: Data?
        let failureKind: Int
        let statusCode: Int
        let retryAfterSeconds: Double
    }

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
        let fallback = PreviewOutcome(
            title: nil, siteName: nil, image: nil,
            failureKind: 1, statusCode: URLError.cannotLoadFromNetwork.rawValue, retryAfterSeconds: 0
        )
        let outcome = await channel.call(fallback: fallback) { proxy, finish in
            proxy.fetchLinkPreview(urlString: url.absoluteString) { title, siteName, data, kind, status, retryAfter in
                finish(PreviewOutcome(
                    title: title, siteName: siteName, image: data,
                    failureKind: kind, statusCode: status, retryAfterSeconds: retryAfter
                ))
            }
        }
        guard !Task.isCancelled else { throw CancellationError() }
        if outcome.failureKind == 0 {
            return URLPreviewResult(
                title: outcome.title,
                ogImageData: outcome.image,
                faviconData: nil,
                siteName: outcome.siteName
            )
        }
        throw Self.mapError(
            failureKind: outcome.failureKind,
            statusCode: outcome.statusCode,
            retryAfterSeconds: outcome.retryAfterSeconds
        )
    }

    func downloadPicture(from url: URL, accept: String) async -> Data? {
        if case let .success(data) = await downloadPictureOutcome(from: url, accept: accept) {
            return data
        }
        return nil
    }

    func downloadPictureOutcome(
        from url: URL, accept: String
    ) async
    -> Result<Data?, URLMetadataFetcher.FetchError> {
        let fallback = PictureOutcome(
            data: nil, failureKind: 1, statusCode: URLError.cannotLoadFromNetwork.rawValue, retryAfterSeconds: 0
        )
        let outcome = await channel.call(fallback: fallback) { proxy, finish in
            proxy.downloadPicture(urlString: url.absoluteString, accept: accept) { data, kind, status, retryAfter in
                finish(PictureOutcome(
                    data: data, failureKind: kind, statusCode: status, retryAfterSeconds: retryAfter
                ))
            }
        }
        guard !Task.isCancelled else { return .failure(.transient(.cancelled)) }
        if outcome.failureKind == 0 {
            return .success(outcome.data)
        }
        return .failure(Self.mapError(
            failureKind: outcome.failureKind,
            statusCode: outcome.statusCode,
            retryAfterSeconds: outcome.retryAfterSeconds
        ))
    }

    private static func mapError(
        failureKind: Int, statusCode: Int, retryAfterSeconds: Double
    )
    -> URLMetadataFetcher.FetchError {
        switch failureKind {
        case 1:
            let code = URLError.Code(rawValue: statusCode)
            return .transient(code)
        case 3:
            let retryAfter: TimeInterval? = retryAfterSeconds >= 0 ? retryAfterSeconds : nil
            return .rateLimited(statusCode: statusCode > 0 ? statusCode : 429, retryAfter: retryAfter)
        case 4:
            return .blocked
        default:
            if statusCode > 0 { return .permanentHTTP(statusCode) }
            return .noMetadata
        }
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
