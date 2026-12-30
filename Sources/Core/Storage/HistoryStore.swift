// SPDX-License-Identifier: MIT
import Foundation
import Observation
import os
import SwiftData
import Synchronization

/// The whole history, newest first, for the two surfaces that show it: the shelf and the floating window. Each used to
/// hold its own live `@Query` over every clip (two whole-table fetches, both kept live for the life of the app once a
/// window had been opened). This is one fetch on the main context both windows already use, so the clips are the same
/// objects the cards edit and save. It is loaded at launch (`prefetch`) and then follows every save from what the save
/// changed (`HistorySaveChange`), shown or not: a copy is inserted at the front, a re-copy moves, a delete goes, and
/// the
/// search index follows. Reading the whole history again took 100 ms on the main thread, and it happened inside the
/// shelf opening whenever a copy had been made while it was closed (222 ms to open instead of 53). The whole read is
/// kept for a large change, for a save that does not say what it changed, and after memory pressure (`trim`) has let
/// the history go.
@MainActor
@Observable
public final class HistoryStore {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "HistoryStore")
    private static let incrementalLimit = 200
    static let indexSlice = 250

    public private(set) var items: [ClipboardItem] = [] {
        didSet {
            revision &+= 1
            structuralRevision &+= 1
        }
    }

    public private(set) var pinboards: [Pinboard] = []

    /// Changes whenever the history or a row of its index changes, so a view can list again only when it must.
    public private(set) var revision = 0
    /// Changes only when clip membership, order, or non-search filter fields change, avoiding grid re-runs on
    /// background metadata saves (`linkTitle`, `detectedLanguage`).
    public private(set) var structuralRevision = 0
    /// Changes only when an existing clip's in-place media state (`analysisPending` or `byteSize`) changes, so cards
    /// redraw live when media analysis finishes or a still upgrades to a GIF without re-running filters or reacting to
    /// background metadata saves.
    public private(set) var mediaRevision = 0
    /// Increments only when a sync batch applies or refreshes changes, so views can settle without pop-in bounce.
    public private(set) var syncRevision = 0

    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private var observer: (any NSObjectProtocol)?
    @ObservationIgnored private var isStale = true
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var syncBatchDepth = 0
    @ObservationIgnored private var pendingBatchCatchUp = false
    @ObservationIgnored private var syncBatchObservers: [any NSObjectProtocol] = []
    @ObservationIgnored private var pendingRefresh: Task<Void, Never>?
    @ObservationIgnored private var hiddenRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var initialHydrationTask: Task<Void, Never>?
    @ObservationIgnored private var hydrationGeneration: UInt64 = 0
    @ObservationIgnored private let initialFetchLimit: Int?
    @ObservationIgnored private var hasCompletedFullFetch = false
    @ObservationIgnored private let quietRefreshDelay: Duration
    @ObservationIgnored private let postTrimRefreshDelay: Duration
    @ObservationIgnored private let isHistoryLocked: () -> Bool
    @ObservationIgnored private var wasTrimmed = false
    @ObservationIgnored private var searchTextDropped = false
    /// Saves of this history posted but not yet handled on the main actor (`waitForRefresh`).
    @ObservationIgnored private let savesInFlight = SavesInFlight()
    private struct MediaState: Equatable {
        let analysisPending: Bool
        let byteSize: Int
    }

    @ObservationIgnored private var itemsByID: [UUID: ClipboardItem] = [:]
    @ObservationIgnored private var mediaStatesByID: [UUID: MediaState] = [:]
    @ObservationIgnored var index: HistoryIndex?
    @ObservationIgnored var build: IndexBuild?
    @ObservationIgnored var buildTask: Task<Void, Never>?
    @ObservationIgnored private var memoryPressure: (any DispatchSourceMemoryPressure)?
    @ObservationIgnored private var pendingInserted: Set<PersistentIdentifier> = []
    @ObservationIgnored private var pendingUpdated: Set<PersistentIdentifier> = []
    @ObservationIgnored private var pendingDeleted: Set<PersistentIdentifier> = []
    @ObservationIgnored private var pendingTouchesPinboard = false
    /// How many times the history was read; a test asserts a hidden store does not.
    @ObservationIgnored public private(set) var fetchCount = 0

    /// The rows of an index being built a few hundred at a time, so a first show over thousands of clips never holds
    /// the main thread for a frame.
    struct IndexBuild {
        var remaining: ArraySlice<ClipboardItem>
        var rows: [HistoryRow] = []
    }

    public init(
        container: ModelContainer,
        quietRefreshDelay: Duration = .seconds(2),
        postTrimRefreshDelay: Duration = .seconds(30),
        initialFetchLimit: Int? = nil,
        isHistoryLocked: @escaping () -> Bool = { false }
    ) {
        self.container = container
        self.quietRefreshDelay = quietRefreshDelay
        self.postTrimRefreshDelay = postTrimRefreshDelay
        self.initialFetchLimit = initialFetchLimit
        self.isHistoryLocked = isHistoryLocked
        context = container.mainContext
        let savesInFlight = savesInFlight
        observer = ModelSaveObserver.observeChanges(
            in: container,
            posted: { savesInFlight.add(1) },
            { [weak self] change in
                savesInFlight.add(-1)
                self?.historyWasSaved(change)
                self?.flushPendingBatchIfDrained()
            }
        )
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        pressure.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.handleMemoryPressure() }
        }
        pressure.resume()
        memoryPressure = pressure
        let beginObserver = NotificationCenter.default.addObserver(
            forName: SyncJournal.syncBatchDidBeginNotification, object: container, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncBatchDepth += 1 }
        }
        let endObserver = NotificationCenter.default.addObserver(
            forName: SyncJournal.syncBatchDidEndNotification, object: container, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.syncBatchDepth > 0 else { return }
                self.syncBatchDepth -= 1
                if self.syncBatchDepth == 0 {
                    if self.savesInFlight.isPending {
                        self.pendingBatchCatchUp = true
                    } else if self.isVisible {
                        self.catchUpIfNeeded(fromSync: true)
                    } else if self.isStale {
                        self.scheduleHiddenRefresh()
                    }
                }
            }
        }
        syncBatchObservers = [beginObserver, endObserver]
    }

    isolated deinit {
        hiddenRefreshTask?.cancel()
        initialHydrationTask?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        for batchObserver in syncBatchObservers {
            NotificationCenter.default.removeObserver(batchObserver)
        }
    }

    /// Called as the shelf or the floating window appears or goes away (`visible` is true while either is on screen).
    public func setVisible(_ visible: Bool) {
        isVisible = visible
        if visible {
            cancelHiddenRefresh()
            searchTextDropped = false
            wasTrimmed = false
            catchUpIfNeeded()
        } else {
            pendingRefresh?.cancel()
            pendingRefresh = nil
            if initialHydrationTask != nil, !hasCompletedFullFetch {
                isStale = true
            }
            hydrationGeneration &+= 1
            initialHydrationTask?.cancel()
            initialHydrationTask = nil
        }
    }

    /// True while the initial limited cold-launch fetch has not yet hydrated the full history.
    public var isHydratingInitialFetch: Bool {
        initialFetchLimit != nil && !hasCompletedFullFetch
    }

    /// Applies any saves queued while hidden, or refreshes if the store is stale or its index is not ready.
    /// Returns `true` when any pending state was applied or refreshed.
    @discardableResult
    public func catchUpIfNeeded(fromSync: Bool = false) -> Bool {
        guard !isStale, !(isHydratingInitialFetch && initialHydrationTask == nil) else {
            refresh()
            if fromSync { syncRevision &+= 1 }
            return true
        }
        var applied = false
        if !pendingInserted.isEmpty || !pendingUpdated.isEmpty || !pendingDeleted.isEmpty {
            guard build == nil, index != nil else {
                refresh()
                if fromSync { syncRevision &+= 1 }
                return true
            }
            if pendingTouchesPinboard {
                pendingTouchesPinboard = false
                refreshPinboards()
            }
            let inserted = Array(pendingInserted)
            let updated = Array(pendingUpdated)
            let deleted = Array(pendingDeleted)
            clearPendingClips()
            apply(inserted: inserted, updated: updated, deleted: deleted)
            if fromSync { syncRevision &+= 1 }
            applied = true
        } else if pendingTouchesPinboard {
            pendingTouchesPinboard = false
            refreshPinboards()
            applied = true
        }
        if build == nil, index?.hasSearchText == false {
            startIndexBuild()
            applied = true
        }
        return applied
    }

    func handleMemoryPressure() {
        if isVisible {
            dropSearchText()
        } else {
            trim()
        }
    }

    /// Loads the history before anyone asks for it, so the first show finds it ready. Does nothing once loaded.
    public func prefetch() {
        if isStale || (index == nil && build == nil) { refresh() }
    }

    /// Lets go of the history (memory pressure). The next show, or the next prefetch, reads it again.
    public func trim() {
        pendingRefresh?.cancel()
        pendingRefresh = nil
        cancelHiddenRefresh()
        hydrationGeneration &+= 1
        initialHydrationTask?.cancel()
        initialHydrationTask = nil
        buildTask?.cancel()
        build = nil
        index = nil
        items = []
        itemsByID = [:]
        mediaStatesByID = [:]
        clearPendingQueue()
        pendingBatchCatchUp = false
        wasTrimmed = true
        isStale = true
        hasCompletedFullFetch = false
    }

    public func item(for id: UUID) -> ClipboardItem? {
        itemsByID[id]
    }

    public var hasSearchText: Bool {
        index?.hasSearchText ?? false
    }

    /// Whether Pinned has anything to show, without forcing a synchronous index build.
    public func hasPinned(hidesSensitive: Bool, collectionLock: CollectionLock) -> Bool {
        if let index {
            return index.hasPinned(hidesSensitive: hidesSensitive, collectionLock: collectionLock)
        }
        let descriptor = if hidesSensitive {
            FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.isPinned && $0.isNSFW == false })
        } else {
            FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.isPinned })
        }
        guard let pinned = try? context.fetch(descriptor) else { return false }
        return pinned.contains { clip in
            !clip.isTemplate && collectionLock.admits(collectionID: clip.collectionID, in: nil)
        }
    }

    /// The history as rows, for filtering without touching a clip. Finishes a build still under way, and rebuilds the
    /// text after `dropSearchText()`. Nil only before the first fetch.
    public func searchIndex() -> HistoryIndex? {
        if build != nil { finishBuild() }
        if index == nil || index?.hasSearchText == false {
            guard fetchCount > 0 else { return nil }
            index = HistoryIndex(items: items)
        }
        return index
    }

    /// The history locked or was cleared: the decrypted text goes with `PreviewTextCache`.
    public func dropSearchText() {
        cancelHiddenRefresh()
        if initialHydrationTask != nil, !hasCompletedFullFetch {
            isStale = true
        }
        hydrationGeneration &+= 1
        initialHydrationTask?.cancel()
        initialHydrationTask = nil
        searchTextDropped = true
        buildTask?.cancel()
        build = nil
        index?.dropSearchText()
    }

    /// A clip was edited in a way the index reads (title, note, tags, collection, the sensitive mark).
    public func refreshRow(for item: ClipboardItem) {
        guard var current = searchIndex() else { return }
        // A second reference would make the first change copy every row.
        index = nil
        let filterScopeChanged = current.apply(upserting: [item])
        index = current
        itemsByID[item.id] = item
        let nextMedia = MediaState(analysisPending: item.analysisPending, byteSize: item.byteSize)
        let mediaChanged = mediaStatesByID[item.id].map { $0 != nextMedia } ?? false
        mediaStatesByID[item.id] = nextMedia
        revision &+= 1
        if filterScopeChanged { structuralRevision &+= 1 }
        if mediaChanged { mediaRevision &+= 1 }
    }

    /// Loads at most `initialFetchLimit` newest clips on the first visible unlocked paint, then hydrates the tail (I2).
    public func refresh() {
        pendingRefresh?.cancel()
        pendingRefresh = nil
        cancelHiddenRefresh()
        hydrationGeneration &+= 1
        initialHydrationTask?.cancel()
        initialHydrationTask = nil
        wasTrimmed = false
        searchTextDropped = false
        clearPendingQueue()
        // Security guardrail (I2): never fetch or publish clips while locked.
        guard !isHistoryLocked() else {
            buildTask?.cancel()
            build = nil
            index = nil
            items = []
            itemsByID = [:]
            mediaStatesByID = [:]
            isStale = true
            return
        }
        let activeLimit: Int? = if !hasCompletedFullFetch, let initialFetchLimit, initialFetchLimit > 0, isVisible {
            initialFetchLimit
        } else {
            nil
        }
        fetchCount += 1
        isStale = false
        let fetching = PerfSignposts.shelf.begin("historyRefresh")
        defer { fetching.end() }
        var descriptor = FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        if let activeLimit { descriptor.fetchLimit = activeLimit }
        do {
            let fetched = try context.fetch(descriptor)
            applyFetched(fetched, activeLimit: activeLimit)
        } catch {
            isStale = true
            Self.logger.error("History fetch failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func applyFetched(_ fetched: [ClipboardItem], activeLimit: Int?) {
        let previousMediaStates = mediaStatesByID
        items = fetched
        itemsByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let nextMediaStates = Dictionary(
            items.map { ($0.id, MediaState(analysisPending: $0.analysisPending, byteSize: $0.byteSize)) },
            uniquingKeysWith: { first, _ in first }
        )
        mediaStatesByID = nextMediaStates
        if nextMediaStates.contains(where: { id, state in previousMediaStates[id].map { $0 != state } ?? false }) {
            mediaRevision &+= 1
        }
        refreshPinboards()
        if let activeLimit, fetched.count >= activeLimit {
            buildTask?.cancel()
            build = nil
            index = HistoryIndex(items: fetched)
            hydrationGeneration &+= 1
            let generation = hydrationGeneration
            initialHydrationTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled, let self, self.hydrationGeneration == generation else { return }
                self.initialHydrationTask = nil
                guard self.isVisible, !self.isHistoryLocked(), self.syncBatchDepth == 0 else {
                    self.isStale = true
                    return
                }
                self.hasCompletedFullFetch = true
                self.refresh()
            }
        } else {
            hasCompletedFullFetch = true
            startIndexBuild()
        }
    }

    /// Returns once every save of this history already made has been handled, and any refresh one started has run.
    /// For tests. It waits on those conditions, not on a guess: a save reaches the main actor through a task of the
    /// saving context's priority, so under load it could still be queued when a fixed sleep ran out.
    public func waitForRefresh() async throws {
        try await Task.sleep(for: .milliseconds(150))
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while savesInFlight.isPending || pendingRefresh != nil, ContinuousClock.now < deadline {
            if let pendingRefresh {
                await pendingRefresh.value
            } else {
                try await Task.sleep(for: .milliseconds(5))
            }
        }
    }

    // MARK: - Following saves

    private func refreshPinboards() {
        let descriptor = FetchDescriptor<Pinboard>(sortBy: [SortDescriptor(\.sortOrder)])
        if let fetched = try? context.fetch(descriptor) {
            pinboards = fetched
        }
    }

    func clearPendingQueue() {
        clearPendingClips()
        pendingTouchesPinboard = false
    }

    func clearPendingClips() {
        pendingInserted.removeAll()
        pendingUpdated.removeAll()
        pendingDeleted.removeAll()
    }

    private func flushPendingBatchIfDrained() {
        guard pendingBatchCatchUp, syncBatchDepth == 0, !savesInFlight.isPending else { return }
        pendingBatchCatchUp = false
        if isVisible {
            catchUpIfNeeded(fromSync: true)
        }
    }

    private func historyWasSaved(_ change: HistorySaveChange?) {
        guard isVisible, syncBatchDepth == 0, !pendingBatchCatchUp else {
            queueWhileHidden(change)
            return
        }
        if change == nil || change?.touchesPinboard == true {
            refreshPinboards()
        }
        if let change, change.touchesNoClip { return }
        guard let change, build == nil, index != nil, change.count <= Self.incrementalLimit else {
            // Not loaded, or not told what changed: read it all again, now if someone is looking and at the next show
            // if not.
            scheduleRefresh()
            return
        }
        apply(change)
    }

    private func apply(_ change: HistorySaveChange) {
        apply(inserted: change.inserted, updated: change.updated, deleted: change.deleted)
    }
}

// MARK: - Hidden refresh & incremental apply

private extension HistoryStore {
    func queueWhileHidden(_ change: HistorySaveChange?) {
        guard let change else {
            clearPendingClips()
            pendingTouchesPinboard = true
            isStale = true
            scheduleHiddenRefresh()
            return
        }
        if change.touchesPinboard {
            pendingTouchesPinboard = true
        }
        if change.touchesNoClip { return }
        guard !isStale, build == nil, index != nil else {
            clearPendingClips()
            isStale = true
            scheduleHiddenRefresh()
            return
        }
        for id in change.inserted {
            pendingDeleted.remove(id)
            pendingInserted.insert(id)
        }
        for id in change.updated where !pendingInserted.contains(id) && !pendingDeleted.contains(id) {
            pendingUpdated.insert(id)
        }
        for id in change.deleted {
            pendingInserted.remove(id)
            pendingUpdated.remove(id)
            pendingDeleted.insert(id)
        }
        if pendingInserted.count + pendingUpdated.count + pendingDeleted.count > Self.incrementalLimit {
            clearPendingClips()
            isStale = true
            scheduleHiddenRefresh()
        }
    }

    func apply(
        inserted: [PersistentIdentifier],
        updated: [PersistentIdentifier],
        deleted: [PersistentIdentifier]
    ) {
        guard index != nil else { return }
        let following = PerfSignposts.shelf.begin("historyApply")
        defer { following.end() }
        var gone = Set(deleted)
        forgetItems(gone)
        var filterScopeChanged = !deleted.isEmpty
        var mediaChanged = false
        var fetched: [ClipboardItem] = []
        let changed = Array(Set(inserted + updated))
        if !changed.isEmpty {
            let descriptor = FetchDescriptor<ClipboardItem>(
                predicate: #Predicate { changed.contains($0.persistentModelID) }
            )
            do {
                fetched = try context.fetch(descriptor)
                for item in fetched {
                    // A batch delete names no clip, so a restore can bring an id back while its old row is still here.
                    if let previous = itemsByID[item.id], previous !== item {
                        gone.insert(previous.persistentModelID)
                    }
                    itemsByID[item.id] = item
                    let nextMedia = MediaState(analysisPending: item.analysisPending, byteSize: item.byteSize)
                    if let previous = mediaStatesByID[item.id], previous != nextMedia {
                        mediaChanged = true
                    }
                    mediaStatesByID[item.id] = nextMedia
                }
            } catch {
                Self.logger.error("History change fetch failed: \(error.localizedDescription, privacy: .public)")
                scheduleRefresh()
                return
            }
        }
        guard var current = index else { return }
        // A second reference would make the first change copy every row.
        index = nil
        current.apply(removing: gone)
        if current.apply(upserting: fetched) { filterScopeChanged = true }
        index = current
        let next = current.rows.compactMap { itemsByID[$0.id] }
        if next.count != items.count || !zip(next, items).allSatisfy({ $0 === $1 }) {
            items = next
        } else if !changed.isEmpty || !deleted.isEmpty {
            revision &+= 1
            if filterScopeChanged { structuralRevision &+= 1 }
        }
        if mediaChanged { mediaRevision &+= 1 }
    }

    func forgetItems(_ gone: Set<PersistentIdentifier>) {
        guard !gone.isEmpty else { return }
        for row in index?.rows ?? [] where gone.contains(row.modelID) {
            itemsByID[row.id] = nil
            mediaStatesByID[row.id] = nil
        }
    }

    func scheduleRefresh() {
        isStale = true
        pendingRefresh?.cancel()
        pendingRefresh = Task { [weak self] in
            // A burst of saves (several copies in a row) becomes one read.
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    func cancelHiddenRefresh() {
        hiddenRefreshTask?.cancel()
        hiddenRefreshTask = nil
    }

    func scheduleHiddenRefresh() {
        cancelHiddenRefresh()
        guard !isVisible, !searchTextDropped, !isHistoryLocked() else { return }
        let delay = wasTrimmed ? postTrimRefreshDelay : quietRefreshDelay
        hiddenRefreshTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, !self.isVisible, self.isStale, self.syncBatchDepth == 0,
                  !self.searchTextDropped, !self.isHistoryLocked() else { return }
            self.refresh()
        }
    }
}
