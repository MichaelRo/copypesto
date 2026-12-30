// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

/// Gets the first screenful of the shelf ready a few seconds after launch, so the first open is not the first time
/// anything
/// is decrypted, drawn or decoded: the newest clips' previews and metadata, their source apps' icons and, for pictures,
/// the
/// thumbnail a card would load. Only what the shelf shows first (a dozen clips), never the history, and everything goes
/// into
/// the caches the cards already use and bound, so the footprint grows by a few megabytes at most. Skipped while the
/// history is
/// locked, while the shelf is open, and when the Mac is busy enough that the history has not loaded.
@MainActor
enum ShelfPrewarm {
    static let clipCount = 12
    static let delay = Duration.milliseconds(1500)

    static var isEnabled: Bool {
        let configuration = RuntimeConfiguration.current
        switch configuration.mode {
        case .normal: return true
        case .uiTest:
            // Benchmarks only: a UI test must not see work it did not ask for, and `PESTO_NO_PREWARM` is the A/B's off.
            return configuration.recordsPerfTimeline && ProcessInfo.processInfo.environment["PESTO_NO_PREWARM"] != "1"
        default: return false
        }
    }

    /// Whether a clip may be prewarmed at all: never a secret, never in a locked collection, never NSFW or
    /// user-covered, and never pending.
    static func prewarmsClip(
        _ item: ClipboardItem,
        nsfwMode: NSFWMode,
        collectionLock: CollectionLock
    )
    -> Bool {
        guard !item.isDeleted,
              item.sensitivityRaw == nil,
              !item.analysisPending,
              !item.isNSFW,
              !item.isAlwaysCovered,
              !item.isCoveredByContentFilter(in: nsfwMode),
              collectionLock.admits(collectionID: item.collectionID, in: nil) else
        {
            return false
        }
        return true
    }

    /// A picture that holds a secret, is NSFW/covered, or is still waiting for its scan is decoded only when shown
    /// (ADR 0003).
    static func prewarmsPicture(_ item: ClipboardItem) -> Bool {
        !item.isDeleted && item.type == .image && item.sensitivityRaw == nil && !item.analysisPending
            && !item.isNSFW && !item.isAlwaysCovered
    }

    private static func isCoveredNow(_ appState: AppState) -> Bool {
        appState.isContentCovered(screenSharingPrivacy: AppDefaults.store.value(for: Setting.screenSharingPrivacy))
    }

    static func run(appState: AppState, layoutShelf: @MainActor () -> Void) async {
        guard isEnabled else { return }
        try? await Task.sleep(for: delay)
        // A locked history, a covered shelf, or Low Power Mode must not decrypt or decode clips in the background.
        guard !appState.isHistoryLockedNow(),
              !isCoveredNow(appState),
              !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
        guard let store = appState.historyStore, let container = appState.historyContainer else { return }
        let started = ContinuousClock.now
        let interval = PerfSignposts.shelf.begin("prewarm")
        defer { interval.end() }
        store.catchUpIfNeeded()
        // Snapshot IDs so background deletes during async decode suspensions never fault a detached ClipboardItem.
        let itemIDs = store.items.prefix(clipCount).map(\.id)
        for id in itemIDs {
            let nsfwMode = NSFWMode.Selection.current().displayMode
            guard !appState.isOverlayVisible,
                  !appState.isHistoryLockedNow(),
                  !isCoveredNow(appState) else { return }
            guard let item = store.item(for: id),
                  !item.isDeleted,
                  prewarmsClip(item, nsfwMode: nsfwMode, collectionLock: appState.collectionLock) else { continue }
            _ = item.displayPreviewText
            _ = item.metadata
            _ = SourceIconCache.shared.image(forBundleID: item.sourceBundleID)
            let itemByteSize = item.byteSize
            if prewarmsPicture(item), ThumbnailCache.shared.entry(for: id, byteSize: itemByteSize) == nil {
                let dims = CardSize.dimensions(
                    sizeRaw: AppDefaults.store.value(for: Setting.cardSize),
                    customWidth: AppDefaults.store.value(for: Setting.cardWidth)
                )
                let targetPixel = min(480, max(320, Int((dims.width * 2).rounded())))
                let service = await ThumbnailServices.shared.service(for: container)
                if let result = await service.thumbnail(for: id, maxPixel: targetPixel),
                   let prepared = await PreparedImage.imageAndBackdrop(
                       from: result.data, animated: result.isAnimated, includeBackdrop: true
                   )
                {
                    let liveNSFW = NSFWMode.Selection.current().displayMode
                    guard !Task.isCancelled,
                          !appState.isHistoryLockedNow(),
                          !isCoveredNow(appState) else { return }
                    guard let liveItem = store.item(for: id),
                          !liveItem.isDeleted,
                          prewarmsClip(liveItem, nsfwMode: liveNSFW, collectionLock: appState.collectionLock),
                          prewarmsPicture(liveItem) else { continue }
                    ThumbnailCache.shared.store(
                        .init(
                            image: prepared.image,
                            isAnimated: result.isAnimated,
                            byteSize: liveItem.byteSize,
                            backdrop: prepared.backdrop
                        ),
                        for: id
                    )
                }
            }
            await Task.yield()
        }
        if !appState.isOverlayVisible, !appState.isHistoryLockedNow(), !isCoveredNow(appState) {
            layoutShelf()
        }
        PerfSignposts.shelf.event("prewarmDone", "\((ContinuousClock.now - started).formatted())")
    }
}
