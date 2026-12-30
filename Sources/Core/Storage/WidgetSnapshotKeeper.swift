// SPDX-License-Identifier: MIT
import Foundation
import os
import SwiftData

/// Keeps the Mac's widget snapshot (ADR 0023) as the iOS app keeps its own (ADR 0023): only while a Pesto widget is
/// installed; rewritten a moment after the history changes and at once when the lock, the cover or the theme does, one
/// write at a time so an older snapshot never lands after a newer one; a Locked or Hidden placeholder with no clip
/// while `WidgetSnapshotGate` says so; and with no widget, no file and no key. The app makes one only for a build
/// signed for the widget (`WidgetSharing`).
@MainActor
public final class WidgetSnapshotKeeper {
    /// Where the snapshot and its key live, and what WidgetKit says (nil when it could not say); a test names a
    /// temporary folder, a memory key store and its own answers.
    public struct Target {
        public let file: SealedGroupFile
        public let keys: SharedFileKeyStore
        public let isInstalled: @MainActor () async -> Bool?
        public let reload: @MainActor () -> Void

        public init(
            file: SealedGroupFile, keys: SharedFileKeyStore, isInstalled: @escaping @MainActor () async -> Bool?,
            reload: @escaping @MainActor () -> Void
        ) {
            self.file = file
            self.keys = keys
            self.isInstalled = isInstalled
            self.reload = reload
        }
    }

    /// What the app knows right now, asked before every write.
    public struct Inputs {
        public var gate: @MainActor () -> WidgetSnapshotGate
        public var theme: @MainActor () -> WidgetSnapshot.Theme
        /// False while the history cannot be read (the key is missing): no snapshot is kept then.
        public var canRead: @MainActor () -> Bool
        /// Captures the source-line resolver on `@MainActor` before crossing off-main to read clips.
        public var sourceProvider: @MainActor () -> (@Sendable (ClipboardItem) -> String?)
        /// Captures the source-app look resolver on `@MainActor` before crossing off-main.
        public var sourceAppProvider: @MainActor () -> (@Sendable (ClipboardItem) -> SourceAppLook)
        public var now: @MainActor () -> Date
        /// Optional expiry stamped on the snapshot (e.g. iOS History Lock grace window).
        public var expiresAt: @MainActor (Date) -> Date?
        /// An app's icon as a PNG, read on the main actor once the clips are chosen (ADR 0023).
        public var appIcon: @MainActor (String) -> Data?
        /// When true (iOS Option A, ADR 0023), keep the encrypted snapshot ready whenever enabled and unlocked without
        /// waiting for `WidgetCenter.currentConfigurations()`, so freshly added widgets render immediately.
        public var writesProactively: Bool

        public init(
            gate: @escaping @MainActor () -> WidgetSnapshotGate, theme: @escaping @MainActor () -> WidgetSnapshot.Theme,
            canRead: @escaping @MainActor () -> Bool = { true },
            source: @escaping @Sendable (ClipboardItem) -> String?, now: @escaping @MainActor () -> Date = { Date() },
            appIcon: @escaping @MainActor (String) -> Data? = { _ in nil },
            writesProactively: Bool = false
        ) {
            self.gate = gate
            self.theme = theme
            self.canRead = canRead
            sourceProvider = { source }
            sourceAppProvider = { { $0.sourceAppLook } }
            self.now = now
            expiresAt = { _ in nil }
            self.appIcon = appIcon
            self.writesProactively = writesProactively
        }

        public init(
            gate: @escaping @MainActor () -> WidgetSnapshotGate,
            theme: @escaping @MainActor () -> WidgetSnapshot.Theme,
            canRead: @escaping @MainActor () -> Bool = { true },
            sourceProvider: @escaping @MainActor () -> (@Sendable (ClipboardItem) -> String?),
            sourceAppProvider: @escaping @MainActor () -> (@Sendable (ClipboardItem) -> SourceAppLook) = {
                { $0.sourceAppLook }
            },
            now: @escaping @MainActor () -> Date = { Date() },
            expiresAt: @escaping @MainActor (Date) -> Date? = { _ in nil },
            appIcon: @escaping @MainActor (String) -> Data? = { _ in nil },
            writesProactively: Bool = false
        ) {
            self.gate = gate
            self.theme = theme
            self.canRead = canRead
            self.sourceProvider = sourceProvider
            self.sourceAppProvider = sourceAppProvider
            self.now = now
            self.expiresAt = expiresAt
            self.appIcon = appIcon
            self.writesProactively = writesProactively
        }
    }

    private struct Written: Equatable {
        let gate: WidgetSnapshotGate
        let theme: WidgetSnapshot.Theme
    }

    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "Widget")

    private let target: Target
    private let container: ModelContainer
    private let inputs: Inputs
    private let rewriteDelay: Duration
    private let backfillDelay: Duration
    private var observer: (any NSObjectProtocol)?
    private var rewrite: Task<Void, Never>?
    private var pendingRewriteDeadline: ContinuousClock.Instant?
    private var writes: Task<Void, Never>?
    private var lastSnapshot: WidgetSnapshot?
    private var lastWritten: Written?
    private var writeGeneration: UInt64 = 0
    public private(set) var isInstalled = false

    public init(
        target: Target, container: ModelContainer, inputs: Inputs,
        rewriteDelay: Duration = WidgetSnapshotPolicy.rewriteDelay,
        backfillDelay: Duration = .seconds(2)
    ) {
        self.target = target
        self.container = container
        self.inputs = inputs
        self.rewriteDelay = rewriteDelay
        self.backfillDelay = backfillDelay
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        rewrite?.cancel()
    }

    /// Stops following the history; the file stays as it is.
    public func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        rewrite?.cancel()
        rewrite = nil
    }

    /// Starts following saves in `container` without asking WidgetKit yet.
    public func observeHistory() {
        if observer == nil {
            observer = ModelSaveObserver.observeChanges(in: container) { [weak self] change in
                if let change, change.touchesNoClip, !change.touchesPinboard { return }
                self?.historyChanged()
            }
        }
    }

    /// Follows the history's saves and asks WidgetKit once.
    public func start() async {
        observeHistory()
        await refreshPresence()
    }

    /// Asks whether a Pesto widget is installed. A widget that appeared, or one with nothing written for it yet, gets
    /// the snapshot now; one already kept is left alone (saves and state changes keep it current), so asking costs no
    /// Keychain read, seal or reload on the shelf's way open. None installed, the file and the key go (and with no file
    /// left, the Keychain is not touched). WidgetKit failing to answer changes nothing: it is not a removed widget.
    public func refreshPresence() async {
        if inputs.gate() == .disabled {
            isInstalled = false
            await enqueue { keeper in
                if keeper.target.file.exists { keeper.remove() }
            }
            return
        }
        if inputs.writesProactively {
            let appeared = !isInstalled
            isInstalled = true
            let expected = Written(gate: inputs.gate(), theme: inputs.theme())
            let hasPendingRewrite = rewrite != nil
            let expectedExpiry = inputs.expiresAt(inputs.now())
            let expiryMoved = lastSnapshot != nil && lastSnapshot?.expiresAt != expectedExpiry
            if appeared || !target.file.exists || lastWritten != expected || hasPendingRewrite || expiryMoved {
                rewrite?.cancel()
                rewrite = nil
                pendingRewriteDeadline = nil
                await write()
            }
            return
        }
        guard let installed = await target.isInstalled() else { return }
        let appeared = installed && !isInstalled
        isInstalled = installed
        if installed {
            let expected = Written(gate: inputs.gate(), theme: inputs.theme())
            let hasPendingRewrite = rewrite != nil
            if appeared || lastWritten != expected || hasPendingRewrite { await write() }
        } else if target.file.exists {
            remove()
        }
    }

    public func historyChanged() {
        scheduleRewrite(delay: rewriteDelay, allowsShortening: false)
    }

    /// Strips deleted, covered, secret, or expired clips from disk immediately (0 ms privacy enforcement) and
    /// schedules a debounced full backfill so replacements fill the vacated slots without a multi-context write storm.
    public func narrow(removingClipIDs ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        narrowSnapshot { $0.removing(clipIDs: ids) }
    }

    /// Strips a newly locked collection (and every clip belonging to it) from disk immediately (0 ms privacy
    /// enforcement) and schedules a debounced full backfill.
    public func narrow(removingCollectionID id: UUID, clipIDs: Set<UUID> = []) {
        narrowSnapshot { $0.removing(collectionID: id, clipIDs: clipIDs) }
    }

    /// Flushes any pending debounced backfill immediately (called when entering background).
    public func flushPendingRewrite() async {
        guard rewrite != nil else { return }
        await write()
    }

    private func scheduleRewrite(delay: Duration, allowsShortening: Bool) {
        guard isInstalled, inputs.gate() != .disabled else { return }
        let targetDeadline = ContinuousClock.now + delay
        if !allowsShortening, rewrite != nil, let existing = pendingRewriteDeadline, existing > targetDeadline {
            return
        }
        rewrite?.cancel()
        pendingRewriteDeadline = targetDeadline
        rewrite = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.pendingRewriteDeadline = nil
            await self?.write()
        }
    }

    private func narrowSnapshot(_ transform: (WidgetSnapshot) -> WidgetSnapshot) {
        rewrite?.cancel()
        rewrite = nil
        pendingRewriteDeadline = nil
        let gate = inputs.gate()
        if gate == .disabled {
            removeIfKept()
            return
        }
        guard isInstalled || target.file.exists else { return }
        guard inputs.canRead() else {
            dropFile()
            return
        }
        if gate != .clips {
            emptyNow()
            return
        }
        writeGeneration &+= 1
        if let current = lastSnapshot {
            let narrowed = transform(current)
            let theme = inputs.theme()
            store(narrowed, as: Written(gate: gate, theme: theme))
        } else {
            performEmpty()
        }
        scheduleRewrite(delay: backfillDelay, allowsShortening: true)
    }

    /// The lock, the cover or the theme may have moved: a snapshot that no longer matches them is written again now.
    public func stateMayHaveChanged() async {
        let gate = inputs.gate()
        if gate == .disabled {
            return removeIfKept()
        }
        guard isInstalled else {
            if target.file.exists, gate != .clips { dropFile() }
            return
        }
        guard lastWritten != Written(gate: gate, theme: inputs.theme()) else { return }
        await write()
    }

    /// Writes what the store holds now, after any write still running.
    public func write() async {
        rewrite?.cancel()
        rewrite = nil
        pendingRewriteDeadline = nil
        await enqueue { keeper in await keeper.performWrite() }
    }

    /// Clear History: writes an empty (or locked) snapshot immediately after any in-flight write, so cleared clips
    /// cannot linger on the Home Screen.
    public func empty() async {
        rewrite?.cancel()
        rewrite = nil
        guard isInstalled || target.file.exists else { return }
        await enqueue { keeper in keeper.performEmpty() }
    }

    /// Synchronous lock/clear fast-path: replaces any existing snapshot immediately with Locked or Empty.
    public func emptyNow() {
        writeGeneration &+= 1
        rewrite?.cancel()
        rewrite = nil
        guard isInstalled || target.file.exists else { return }
        performEmpty()
    }

    private func enqueue(_ body: @escaping @MainActor (WidgetSnapshotKeeper) async -> Void) async {
        let previous = writes
        let next = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            await body(self)
        }
        writes = next
        await next.value
    }

    private func performEmpty() {
        writeGeneration &+= 1
        lastSnapshot = nil
        lastWritten = nil
        let gate = inputs.gate()
        guard gate != .disabled, isInstalled else {
            if target.file.exists { remove() }
            return
        }
        let theme = inputs.theme()
        let now = inputs.now()
        let snapshot = gate == .locked ? WidgetSnapshot.locked(theme: theme, at: now)
            : WidgetSnapshot.empty(theme: theme, at: now)
        do {
            try target.file.write(snapshot, with: target.keys.loadOrCreate())
            lastWritten = Written(gate: gate, theme: theme)
        } catch {
            Self.logger.error("The widget snapshot was not emptied: \(error.localizedDescription, privacy: .public)")
            target.file.remove()
        }
        target.reload()
    }

    public func remove() {
        writeGeneration &+= 1
        rewrite?.cancel()
        rewrite = nil
        lastSnapshot = nil
        lastWritten = nil
        target.file.remove()
        target.keys.remove()
        target.reload()
    }

    private func removeIfKept() {
        if target.file.exists || lastWritten != nil { remove() }
    }

    private func performWrite() async {
        let gate = inputs.gate()
        if gate == .disabled {
            return removeIfKept()
        }
        guard isInstalled else { return }
        guard inputs.canRead() else { return dropFile() }
        let theme = inputs.theme()
        if let placeholder = gate.placeholder(theme: theme, at: inputs.now()) {
            return store(placeholder, as: Written(gate: gate, theme: theme))
        }
        let now = inputs.now()
        let expiresAt = inputs.expiresAt(now)
        let source = inputs.sourceProvider()
        let sourceApp = inputs.sourceAppProvider()
        let request = SnapshotRequest(
            now: now, theme: theme, previous: lastSnapshot, sourceApp: sourceApp, source: source
        )
        let generation = writeGeneration
        let storeGeneration = StoreMutationGate.generation(for: container)
        do {
            let snapshot = try await Self.snapshot(container: container, request: request)
            guard writeGeneration == generation else { return }
            if StoreMutationGate.generation(for: container) != storeGeneration {
                historyChanged()
                return
            }
            // The lock, cover, or disabled setting may have changed while the clips were read.
            let after = inputs.gate()
            if after == .disabled {
                return removeIfKept()
            }
            guard after == .clips else {
                return store(after.placeholder(theme: theme, at: inputs.now()), as: Written(gate: after, theme: theme))
            }
            store(
                snapshot.withExpiresAt(expiresAt).attachingAppIcons(inputs.appIcon),
                as: Written(gate: gate, theme: theme)
            )
        } catch is CancellationError {
            return
        } catch {
            guard writeGeneration == generation else { return }
            Self.logger.error("The widget snapshot was not read: \(error.localizedDescription, privacy: .public)")
            dropFile()
        }
    }

    private func store(_ snapshot: WidgetSnapshot?, as written: Written) {
        // The widget may have gone while the clips were read: `remove()` has run, and nothing may bring the file or
        // the key back.
        guard isInstalled else { return }
        guard let snapshot else { return dropFile() }
        do {
            try target.file.write(snapshot, with: target.keys.loadOrCreate())
            lastSnapshot = snapshot.allClips.isEmpty ? nil : snapshot
            lastWritten = written
            target.reload()
        } catch {
            Self.logger.error("The widget snapshot was not written: \(error.localizedDescription, privacy: .public)")
            dropFile()
        }
    }

    /// A snapshot that could not be written again must not leave the old one behind: it may hold a clip deleted or
    /// made secret since.
    private func dropFile() {
        lastSnapshot = nil
        lastWritten = nil
        guard target.file.exists else { return }
        target.file.remove()
        target.reload()
    }

    private struct SnapshotRequest {
        let now: Date
        let theme: WidgetSnapshot.Theme
        let previous: WidgetSnapshot?
        let sourceApp: @Sendable (ClipboardItem) -> SourceAppLook
        let source: @Sendable (ClipboardItem) -> String?
    }

    /// Off the main actor, with a context of its own, so decoding a picture's thumbnail does not hold up the shelf.
    @concurrent
    private static func snapshot(
        container: ModelContainer, request: SnapshotRequest
    ) async throws
    -> WidgetSnapshot {
        try await WidgetSnapshotSelection.snapshotAsync(
            in: container, now: request.now, theme: request.theme, previous: request.previous,
            sourceApp: request.sourceApp, lockedCollections: LockedCollections.current(), source: request.source
        )
    }
}
