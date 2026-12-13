// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import PestoCoreNetworking

final class MediaHelperService: NSObject, MediaHelperXPCProtocol, NSXPCListenerDelegate, Sendable {
    private static let maxReplyBytes = URLMetadataFetcher.maxDownloadBytes

    func listener(_: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        newConnection.exportedInterface = NSXPCInterface(with: (any MediaHelperXPCProtocol).self)
        newConnection.exportedObject = self
        newConnection.resume()
        return true
    }

    func fetchLinkPreview(urlString: String, reply: @escaping (String?, String?, Data?, Bool) -> Void) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (String?, String?, Data?, Bool) -> Void).self)
        guard urlString.utf8.count <= 4096,
              let url = URL(string: urlString),
              LinkPreviewEligibility.isEligible(url) else
        {
            sendReply(nil, nil, nil, false)
            return
        }
        Task {
            do {
                let result = try await URLMetadataFetcher.fetchPreviewDirectly(url: url)
                let image = result.ogImageData.flatMap { $0.count <= Self.maxReplyBytes ? $0 : nil }
                sendReply(result.title, result.siteName, image, true)
            } catch {
                sendReply(nil, nil, nil, false)
            }
        }
    }

    func downloadPicture(urlString: String, accept: String, reply: @escaping (Data?) -> Void) {
        let sendReply = unsafeBitCast(reply, to: (@Sendable (Data?) -> Void).self)
        guard urlString.utf8.count <= 4096,
              accept.utf8.count <= 256,
              let url = URL(string: urlString),
              LinkPreviewEligibility.isEligible(url) else
        {
            sendReply(nil)
            return
        }
        Task {
            let data = await URLMetadataFetcher.downloadPictureDirectly(from: url, accept: accept)
            let bounded = data.flatMap { $0.count <= Self.maxReplyBytes ? $0 : nil }
            sendReply(bounded)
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
