// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import PestoCoreNetworking

final class MediaHelperService: NSObject, MediaHelperXPCProtocol, NSXPCListenerDelegate, Sendable {
    private static let maxReplyBytes = URLMetadataFetcher.maxDownloadBytes
    private let throttle = HostThrottle()

    private actor HostThrottle {
        private var nextAllowedByHost: [String: ContinuousClock.Instant] = [:]
        private let interval: Duration = .milliseconds(750)

        func waitTurn(for url: URL) async -> Bool {
            guard !Task.isCancelled else { return false }
            guard let host = url.host?.lowercased(), !host.isEmpty else { return true }
            let now = ContinuousClock.now
            if let next = nextAllowedByHost[host], next > now {
                let wait = now.duration(to: next)
                nextAllowedByHost[host] = next + interval
                do { try await Task.sleep(for: wait) } catch { return false }
            } else {
                nextAllowedByHost[host] = now + interval
            }
            if nextAllowedByHost.count > 100 {
                let current = ContinuousClock.now
                nextAllowedByHost = nextAllowedByHost.filter { $0.value > current }
            }
            return !Task.isCancelled
        }
    }

    func listener(_: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        newConnection.exportedInterface = NSXPCInterface(with: (any MediaHelperXPCProtocol).self)
        newConnection.exportedObject = self
        newConnection.resume()
        return true
    }

    func fetchLinkPreview(urlString: String, reply: @escaping (String?, String?, Data?, Int, Int, Double) -> Void) {
        let sendReply = unsafeBitCast(
            reply, to: (@Sendable (String?, String?, Data?, Int, Int, Double) -> Void).self
        )
        guard urlString.utf8.count <= 4096,
              let url = URL(string: urlString),
              LinkPreviewEligibility.isEligible(url),
              !SearchEngineHosts.forbidsAutomatedNetworkFetch(url) else
        {
            sendReply(nil, nil, nil, 4, 0, 0)
            return
        }
        let hostThrottle = throttle
        Task {
            do {
                let result = try await URLMetadataFetcher.fetchPreviewDirectly(url: url) { target in
                    guard !SearchEngineHosts.forbidsAutomatedNetworkFetch(target) else { return false }
                    return await hostThrottle.waitTurn(for: target)
                }
                let image = result.ogImageData.flatMap { $0.count <= Self.maxReplyBytes ? $0 : nil }
                sendReply(result.title, result.siteName, image, 0, 200, 0)
            } catch let fetchError as URLMetadataFetcher.FetchError {
                switch fetchError {
                case let .transient(code):
                    sendReply(nil, nil, nil, 1, code.rawValue, 0)
                case let .rateLimited(statusCode, retryAfter):
                    sendReply(nil, nil, nil, 3, statusCode, retryAfter ?? -1)
                case .blocked:
                    sendReply(nil, nil, nil, 4, 403, 0)
                case .noMetadata:
                    sendReply(nil, nil, nil, 2, 0, 0)
                case let .permanentHTTP(code):
                    sendReply(nil, nil, nil, 2, code, 0)
                }
            } catch is CancellationError {
                sendReply(nil, nil, nil, 1, URLError.cancelled.rawValue, 0)
            } catch {
                let isTransient = URLMetadataFetcher.isTransientError(error)
                let code = (error as? URLError)?.code.rawValue ?? 0
                sendReply(nil, nil, nil, isTransient ? 1 : 2, code, 0)
            }
        }
    }

    func downloadPicture(urlString: String, accept: String, reply: @escaping (Data?, Int, Int, Double) -> Void) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Data?, Int, Int, Double) -> Void).self)
        guard urlString.utf8.count <= 4096,
              accept.utf8.count <= 256,
              let url = URL(string: urlString),
              LinkPreviewEligibility.isEligible(url),
              !SearchEngineHosts.forbidsAutomatedNetworkFetch(url) else
        {
            sendReply(nil, 4, 403, 0)
            return
        }
        let hostThrottle = throttle
        Task {
            guard await hostThrottle.waitTurn(for: url) else {
                sendReply(nil, 1, URLError.cancelled.rawValue, 0)
                return
            }
            switch await URLMetadataFetcher.downloadPictureOutcomeDirectly(from: url, accept: accept) {
            case let .success(data):
                let bounded = data.flatMap { $0.count <= Self.maxReplyBytes ? $0 : nil }
                sendReply(bounded, 0, 200, 0)
            case let .failure(fetchError):
                switch fetchError {
                case let .transient(code):
                    sendReply(nil, 1, code.rawValue, 0)
                case let .rateLimited(statusCode, retryAfter):
                    sendReply(nil, 3, statusCode, retryAfter ?? -1)
                case .blocked:
                    sendReply(nil, 4, 403, 0)
                case .noMetadata:
                    sendReply(nil, 2, 0, 0)
                case let .permanentHTTP(code):
                    sendReply(nil, 2, code, 0)
                }
            }
        }
    }

    #if DEBUG
    func sandboxSelfTest(probePath: String, reply: @escaping (Bool, Bool) -> Void) {
        let canRead = FileManager.default.isReadableFile(atPath: probePath)
        let isSandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
        reply(canRead, isSandboxed)
    }
    #endif
}
