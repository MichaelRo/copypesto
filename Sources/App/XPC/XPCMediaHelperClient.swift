// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore
import PestoCoreNetworking
import Synchronization

actor XPCMediaHelperClient: MediaFetchBackend {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "XPCMediaHelper")
    private static let requestTimeout: Duration = .seconds(25)

    private struct PreviewOutcome {
        let title: String?
        let siteName: String?
        let image: Data?
        let failureKind: Int
        let statusCode: Int
        let retryAfterSeconds: Double
    }

    private struct SandboxProbeOutcome {
        let canRead: Bool
        let isSandboxed: Bool
    }

    private let serviceName: String
    private var connection: NSXPCConnection?
    private var connectionToken = UUID()

    init(serviceName: String = AppIdentity.mediaHelperBundleID) {
        self.serviceName = serviceName
    }

    func fetchLinkPreview(url: URL) async throws -> URLPreviewResult {
        let fallback = PreviewOutcome(
            title: nil, siteName: nil, image: nil,
            failureKind: 1, statusCode: URLError.cannotLoadFromNetwork.rawValue, retryAfterSeconds: 0
        )
        let outcome = await call(fallback: fallback) { proxy, finish in
            proxy.fetchLinkPreview(urlString: url.absoluteString) { title, siteName, data, kind, status, retryAfter in
                finish(PreviewOutcome(
                    title: title, siteName: siteName, image: data,
                    failureKind: kind, statusCode: status, retryAfterSeconds: retryAfter
                ))
            }
        }
        guard !Task.isCancelled else { throw CancellationError() }
        switch outcome.failureKind {
        case 0:
            return URLPreviewResult(
                title: outcome.title,
                ogImageData: outcome.image,
                faviconData: nil,
                siteName: outcome.siteName
            )
        case 1:
            let code = URLError.Code(rawValue: outcome.statusCode)
            throw URLMetadataFetcher.FetchError.transient(code)
        case 3:
            let retryAfter: TimeInterval? = outcome.retryAfterSeconds >= 0 ? outcome.retryAfterSeconds : nil
            throw URLMetadataFetcher.FetchError.rateLimited(
                statusCode: outcome.statusCode > 0 ? outcome.statusCode : 429,
                retryAfter: retryAfter
            )
        case 4:
            throw URLMetadataFetcher.FetchError.blocked
        default:
            if outcome.statusCode > 0 {
                throw URLMetadataFetcher.FetchError.permanentHTTP(outcome.statusCode)
            }
            throw URLMetadataFetcher.FetchError.noMetadata
        }
    }

    func downloadPicture(from url: URL, accept: String) async -> Data? {
        await call(fallback: nil) { proxy, finish in
            proxy.downloadPicture(urlString: url.absoluteString, accept: accept) { data in
                finish(data)
            }
        }
    }

    #if DEBUG
    func sandboxSelfTest(probePath: String) async -> (canRead: Bool, isSandboxed: Bool)? {
        let outcome: SandboxProbeOutcome? = await call(fallback: nil) { proxy, finish in
            proxy.sandboxSelfTest(probePath: probePath) { canRead, isSandboxed in
                finish(SandboxProbeOutcome(canRead: canRead, isSandboxed: isSandboxed))
            }
        }
        return outcome.map { ($0.canRead, $0.isSandboxed) }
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
        conn.remoteObjectInterface = NSXPCInterface(with: (any MediaHelperXPCProtocol).self)
        conn.interruptionHandler = { [weak self] in
            Self.logger.warning("PestoMediaHelper interrupted; dropping connection")
            Task { await self?.dropConnection(matching: token) }
        }
        conn.invalidationHandler = { [weak self] in
            Self.logger.warning("PestoMediaHelper invalidated")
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

    private struct CallState<T: Sendable> {
        var continuation: CheckedContinuation<T, Never>?
        var timeout: Task<Void, Never>?
        var finished = false
    }

    private func call<T: Sendable>(
        fallback: T,
        invoke: @escaping @Sendable (any MediaHelperXPCProtocol, @escaping @Sendable (T) -> Void) -> Void
    ) async
    -> T {
        guard !Task.isCancelled else { return fallback }
        let (conn, token) = activeConnection()
        let gate = Mutex(CallState<T>())
        let finish: @Sendable (T) -> Void = { value in
            let (pending, timeout) = gate.withLock { state -> (CheckedContinuation<T, Never>?, Task<Void, Never>?) in
                guard !state.finished else { return (nil, nil) }
                state.finished = true
                let next = state.continuation
                let timer = state.timeout
                state.continuation = nil
                state.timeout = nil
                return (next, timer)
            }
            timeout?.cancel()
            pending?.resume(returning: value)
        }

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let alreadyFinished: Bool = gate.withLock { state in
                    if state.finished { return true }
                    state.continuation = continuation
                    return false
                }
                if alreadyFinished || Task.isCancelled {
                    finish(fallback)
                    return
                }
                let timeout = Task { [weak self] in
                    try? await Task.sleep(for: Self.requestTimeout)
                    guard !Task.isCancelled else { return }
                    let shouldInvalidate = gate.withLock { !$0.finished }
                    guard shouldInvalidate else { return }
                    Self.logger.error("PestoMediaHelper request timed out; invalidating helper")
                    await self?.invalidateConnection(matching: token)
                    finish(fallback)
                }
                let cancelTimerNow: Bool = gate.withLock { state in
                    if state.finished { return true }
                    state.timeout = timeout
                    return false
                }
                if cancelTimerNow {
                    timeout.cancel()
                    return
                }

                guard let proxy = conn.remoteObjectProxyWithErrorHandler({ error in
                    Self.logger.error("PestoMediaHelper XPC error: \(error.localizedDescription, privacy: .public)")
                    finish(fallback)
                }) as? any MediaHelperXPCProtocol else {
                    finish(fallback)
                    return
                }
                invoke(proxy, finish)
            }
        } onCancel: {
            finish(fallback)
        }
    }
}
