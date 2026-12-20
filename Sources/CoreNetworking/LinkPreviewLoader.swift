// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore

/// Fetches a link clip's page title, site name and picture once and stores them, for an app with no card view to do it
/// (the iPhone and iPad library; the Mac's card does the same steps in `ClipboardCard+Loading`). The Link Previews
/// switch, the address checks and a locked history are decided here (ADR 0005); a clip is fetched once, whatever the
/// result.
@MainActor
public struct LinkPreviewLoader {
    public typealias Fetch = @MainActor (URL) async throws -> URLPreviewResult

    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "LinkPreviewLoader")

    private let fetch: @MainActor (URL, @escaping @MainActor @Sendable () -> Bool) async throws -> URLPreviewResult
    private let images: LinkPreviewImageStore
    private let isEnabled: @MainActor () -> Bool
    private let nsfwMode: @MainActor () -> NSFWMode
    private let screener: any ImageSensitivityScreening
    private let learnedRules: @MainActor () -> LearnedSensitivityRules

    public init(
        fetch: Fetch? = nil,
        images: LinkPreviewImageStore = LinkPreviewImageStore(),
        isEnabled: @escaping @MainActor () -> Bool = { LinkPreviewPolicy.isEnabled() },
        nsfwMode: @escaping @MainActor () -> NSFWMode = { NSFWMode.current() },
        screener: any ImageSensitivityScreening = OnDeviceImageScreener(),
        learnedRules: @escaping @MainActor () -> LearnedSensitivityRules = { LearnedRuleStore.shared.applied() }
    ) {
        if let fetch {
            self.fetch = { url, _ in try await fetch(url) }
        } else {
            self.fetch = { url, mayContinue in
                try await URLMetadataFetcher.shared.fetch(url: url, mayContinue: mayContinue)
            }
        }
        self.images = images
        self.isEnabled = isEnabled
        self.nsfwMode = nsfwMode
        self.screener = screener
        self.learnedRules = learnedRules
    }

    /// The address to fetch for this clip now, or nil: not a link, the switch off, the history locked, a secret, an
    /// address that is not a public web page, or one already fetched on the current pipeline version.
    public static func address(
        for item: ClipboardItem,
        isEnabled: Bool,
        isHistoryLocked: Bool,
        hasStoredImage: Bool = false
    )
    -> URL? {
        guard item.type == .url, isEnabled, !isHistoryLocked, item.sensitivityRaw == nil,
              item.needsLinkPreviewFetch(hasStoredImage: hasStoredImage), !item.analysisPending,
              let link = URL(string: item.displayPreviewText),
              LinkPreviewEligibility.isEligible(link) else { return nil }
        return link
    }

    public nonisolated static func isTransient(_ error: any Error) -> Bool {
        URLMetadataFetcher.isTransientError(error)
    }

    /// Definitive page failures (such as 404 or missing metadata) mark the clip fetched so it is not retried.
    /// Transient transport errors and `.blocked` refusals (for instance behind a temporary local proxy, ADR 0005)
    /// leave the clip eligible once the network changes.
    public nonisolated static func marksClipAsFetched(after error: any Error) -> Bool {
        if isTransient(error) { return false }
        if let fetchError = error as? URLMetadataFetcher.FetchError, fetchError == .blocked {
            return false
        }
        return true
    }

    /// Fetches and stores the preview. Returns whether a picture was stored, so a card can load it.
    @discardableResult
    public func load(
        _ item: ClipboardItem,
        hasStoredImage: Bool = false,
        isHistoryLocked: @escaping @MainActor @Sendable () -> Bool,
        editor: ClipEditor
    ) async
    -> Bool {
        guard let link = Self.address(
            for: item, isEnabled: isEnabled(), isHistoryLocked: isHistoryLocked(), hasStoredImage: hasStoredImage
        ) else {
            return false
        }
        let id = item.id
        let result: URLPreviewResult
        do {
            result = try await fetch(link) { !isHistoryLocked() }
        } catch {
            if !Task.isCancelled, !isHistoryLocked(), Self.marksClipAsFetched(after: error) {
                editor.applyDerived(to: item, changesFilter: false, reportsFailure: false) {
                    $0.linkPreviewFetched = true
                    $0.linkPreviewVersion = ClipboardItem.currentLinkPreviewVersion
                }
            }
            return false
        }
        guard !Task.isCancelled, !isHistoryLocked(), !item.isDeleted, item.type == .url else { return false }
        var explicit = false
        let mode = nsfwMode()
        let learned = learnedRules()
        if mode.detectsContent, !item.isNSFW {
            explicit = LearnedSensitivityJudge.isExplicitLink(
                item.displayPreviewText,
                metadata: .init(title: result.title, description: nil, siteName: result.siteName),
                rules: learned
            )
            if !explicit, let data = result.ogImageData { explicit = await screener.isSensitive(imageData: data) }
        }
        guard !Task.isCancelled, !isHistoryLocked(), !item.isDeleted else { return false }
        var storedPicture = false
        if let data = result.ogImageData {
            storedPicture = await saveImageOffMain(data, for: id)
        }
        guard !Task.isCancelled, !isHistoryLocked(), !item.isDeleted else { return false }
        editor.applyDerived(to: item, changesFilter: explicit, reportsFailure: explicit) {
            if $0.ogTitle != result.title { $0.ogTitle = result.title }
            if $0.ogSiteName != result.siteName { $0.ogSiteName = result.siteName }
            $0.linkPreviewFetched = true
            $0.linkPreviewVersion = ClipboardItem.currentLinkPreviewVersion
            if explicit { $0.isNSFW = true }
        }
        return storedPicture
    }

    private func saveImageOffMain(_ data: Data, for id: UUID) async -> Bool {
        let store = images
        do {
            try await Task.detached(priority: .utility) {
                try store.save(data, for: id)
            }.value
            return true
        } catch {
            Self.logger
                .error("A link preview picture was not saved: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
