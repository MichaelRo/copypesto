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
        let ok: Bool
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
        let fallback = PreviewOutcome(title: nil, siteName: nil, image: nil, ok: false)
        let outcome = await call(fallback: fallback) { proxy, finish in
            proxy.fetchLinkPreview(urlString: url.absoluteString) { title, siteName, data, ok in
                finish(PreviewOutcome(title: title, siteName: siteName, image: data, ok: ok))
            }
        }
        guard outcome.ok else { throw URLError(.cannotLoadFromNetwork) }
        return URLPreviewResult(
            title: outcome.title,
            ogImageData: outcome.image,
            faviconData: nil,
            siteName: outcome.siteName
        )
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

    private func call<T: Sendable>(
        fallback: T,
        invoke: @escaping @Sendable (any MediaHelperXPCProtocol, @escaping @Sendable (T) -> Void) -> Void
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
                Self.logger.error("PestoMediaHelper request timed out; invalidating helper")
                await self?.invalidateConnection(matching: token)
                finish(fallback)
            }

            let wrappedFinish: @Sendable (T) -> Void = { value in
                timeout.cancel()
                finish(value)
            }

            guard let proxy = conn.remoteObjectProxyWithErrorHandler({ error in
                Self.logger.error("PestoMediaHelper XPC error: \(error.localizedDescription, privacy: .public)")
                wrappedFinish(fallback)
            }) as? any MediaHelperXPCProtocol else {
                wrappedFinish(fallback)
                return
            }
            invoke(proxy, wrappedFinish)
        }
    }
}
