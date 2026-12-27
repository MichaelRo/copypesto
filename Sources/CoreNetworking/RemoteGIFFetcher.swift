// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// The fetch behind a browser's Copy Image, which hands over a still picture and names the GIF's address: it follows
/// the Link Previews switch and the address checks of a preview, and a locked history causes no request (ADR 0005).
public enum RemoteGIFFetcher {
    public static func make(
        isHistoryLocked: @escaping @Sendable () async -> Bool,
        isEnabled: @escaping @Sendable () -> Bool = { LinkPreviewPolicy.isEnabled() },
        requestBudget: URLMetadataFetcher? = nil,
        download: (@Sendable (URL) async -> Data?)? = nil
    )
        -> @Sendable (URL) async -> Data?
    {
        { address in
            let mayFetch: @Sendable () async -> Bool = {
                let locked = await isHistoryLocked()
                return LinkPreviewPolicy.mayFetchGIF(isEnabled: isEnabled(), isEligible: true, isHistoryLocked: locked)
            }
            guard LinkPreviewEligibility.isEligible(address),
                  !SearchEngineHosts.forbidsAutomatedNetworkFetch(address),
                  await mayFetch(), !Task.isCancelled else { return nil }
            let budget: URLMetadataFetcher = if let requestBudget {
                requestBudget
            } else {
                await URLMetadataFetcher.shared
            }
            if let download {
                return await budget.fetchRemotePicture(from: address, mayFetch: mayFetch, download: download)
            }
            return await budget.fetchRemotePictureOutcome(from: address, mayFetch: mayFetch) {
                await URLMetadataFetcher.downloadPictureOutcome(from: $0)
            }
        }
    }

    public static func makeOutcome(
        isHistoryLocked: @escaping @Sendable () async -> Bool,
        isEnabled: @escaping @Sendable () -> Bool = { LinkPreviewPolicy.isEnabled() },
        requestBudget: URLMetadataFetcher? = nil
    )
        -> @Sendable (URL) async -> RemoteGIFOutcome
    {
        { address in
            let mayFetch: @Sendable () async -> Bool = {
                let locked = await isHistoryLocked()
                return LinkPreviewPolicy.mayFetchGIF(isEnabled: isEnabled(), isEligible: true, isHistoryLocked: locked)
            }
            guard LinkPreviewEligibility.isEligible(address),
                  !SearchEngineHosts.forbidsAutomatedNetworkFetch(address),
                  await mayFetch(), !Task.isCancelled else { return .failed }
            let budget: URLMetadataFetcher = if let requestBudget {
                requestBudget
            } else {
                await URLMetadataFetcher.shared
            }
            return await budget.fetchRemotePictureResult(from: address, mayFetch: mayFetch) {
                await URLMetadataFetcher.downloadPictureOutcome(from: $0)
            }
        }
    }
}
