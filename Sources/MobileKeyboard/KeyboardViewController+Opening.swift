// SPDX-License-Identifier: MIT
import CryptoKit
#if DEBUG || PESTO_TEST_HOOKS
import Darwin
#endif
import Foundation
import os
import PestoExtensionCore
import PestoMobileUI

extension KeyboardViewController {
    nonisolated static func open(_ file: QuickInsertFile, benchRoot: URL? = nil) -> Opened? {
        let now = Date.now
        let stages = PerfStages(PerfSignposts.keyboard, first: "keyFetch")
        defer { stages.finish() }
        #if DEBUG || PESTO_TEST_HOOKS
        let t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        #endif
        do {
            let (resolvedBench, resolvedKey) = try resolveBenchAndKey(benchRoot: benchRoot)
            guard let key = resolvedKey else {
                let emptyMenu = KeyboardMenu(hasFullAccess: true, now: now) { nil }
                return Opened(set: nil, additions: .init(), key: nil, menu: emptyMenu, predecodedThumbnails: [])
            }
            #if DEBUG || PESTO_TEST_HOOKS
            let tKey = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            #endif
            stages.next("fileOpen")
            let set = try readSetIfPresent(from: file, key: key)
            #if DEBUG || PESTO_TEST_HOOKS
            let tFile = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            #endif
            let isLocked = set?.isLockedAt(now) == true
            stages.next("additionsOpen")
            let additions = readAdditions(set: set, isLocked: isLocked, key: key, benchRoot: resolvedBench)
            #if DEBUG || PESTO_TEST_HOOKS
            let tAdd = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            #endif
            stages.next("menuBuild")
            let menu = KeyboardMenu(hasFullAccess: true, now: now) { set?.showing(additions.items, at: now) }
            #if DEBUG || PESTO_TEST_HOOKS
            let tMenu = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            #endif
            // Decouple thumbnail decode from open() so text/code/link cards commit immediately; top-6 image thumbnails
            // decode in parallel right after `commitOpened` (K2).
            var result = Opened(
                set: set, additions: additions, key: isLocked ? nil : key,
                menu: menu, predecodedThumbnails: []
            )
            #if DEBUG || PESTO_TEST_HOOKS
            let tEnd = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            result.benchRoot = resolvedBench
            result.stageTimings = OpenStageTimings(
                keyFetchMs: Double(tKey - t0) / 1e6, fileOpenMs: Double(tFile - tKey) / 1e6,
                additionsOpenMs: Double(tAdd - tFile) / 1e6, menuBuildMs: Double(tMenu - tAdd) / 1e6,
                predecode6Ms: Double(tEnd - tMenu) / 1e6, totalOpenMs: Double(tEnd - t0) / 1e6
            )
            #endif
            return result
        } catch {
            logger.error("The keyboard's set did not open: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    private nonisolated static func resolveBenchAndKey(benchRoot: URL?) throws -> (URL?, SymmetricKey?) {
        #if DEBUG || PESTO_TEST_HOOKS
        let resolvedBench = benchRoot
        let key = resolvedBench != nil
            ? try KeyboardBenchSandbox.keyStore().key()
            : try QuickInsertKeyStore.shared().key()
        return (resolvedBench, key)
        #else
        return try (nil, QuickInsertKeyStore.shared().key())
        #endif
    }

    private nonisolated static func readSetIfPresent(from file: QuickInsertFile, key: SymmetricKey) throws
    -> QuickInsertSet? {
        do {
            return try file.read(with: key)
        } catch QuickInsertError.missing {
            return nil
        }
    }

    nonisolated static func readAdditions(
        set: QuickInsertSet?,
        isLocked: Bool,
        key: SymmetricKey,
        benchRoot: URL? = nil
    )
    -> KeyboardAdditions {
        #if DEBUG || PESTO_TEST_HOOKS
        let candidate = benchRoot.map(KeyboardAdditionsFile.init(root:)) ?? KeyboardAdditionsFile.current
        #else
        let candidate = KeyboardAdditionsFile.current
        #endif
        guard !isLocked, let additionsFile = candidate, additionsFile.exists else {
            return KeyboardAdditions()
        }
        do {
            let raw = try additionsFile.read(setKey: key)
            guard !raw.items.isEmpty else { return KeyboardAdditions() }
            #if DEBUG || PESTO_TEST_HOOKS
            if benchRoot != nil { return raw }
            #endif
            let pending = Set(SharedInbox.current?.pendingFiles().map(\.lastPathComponent) ?? [])
            return raw.current(pendingInboxFiles: pending, setCreatedAt: set?.createdAt)
        } catch {
            logger.error("The keyboard's additions did not open: \(String(describing: error), privacy: .public)")
            return KeyboardAdditions()
        }
    }

    /// Overlaps Keychain XPC + file decrypt/decode + first-screen thumbnail decode with UIHostingController setup
    /// without mutating controller/model state until `viewWillAppear` verifies `isAppearing && hasFullAccess`.
    func startPreloadIfPossible() {
        guard LaunchMode.current != .hostedTests else { return }
        #if DEBUG || PESTO_TEST_HOOKS
        let benchRoot = KeyboardBenchSandbox.activeDirectory
        let candidate = benchRoot.map(QuickInsertFile.init(root:)) ?? QuickInsertFile.current
        #else
        let benchRoot: URL? = nil
        let candidate = QuickInsertFile.current
        #endif
        guard hasFullAccess, let file = candidate else { return }
        let stamp = file.modificationDate
        preloadStamp = .some(stamp)
        preloadTask = Task {
            await Self.openOnInteractiveQueue(file, benchRoot: benchRoot)
        }
        preloadWatchdog?.cancel()
        preloadWatchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, !isAppearing else { return }
            cancelPreload()
        }
    }

    /// Runs synchronous Keychain + quick-insert decrypt/decode on `QOS_CLASS_USER_INTERACTIVE` so warm keyboard wakes
    /// execute on P-cores rather than Swift Concurrency's `.high`/`.userInitiated` E-core pool (P1-4).
    nonisolated static func openOnInteractiveQueue(_ file: QuickInsertFile, benchRoot: URL?) async -> Opened? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInteractive).async {
                continuation.resume(returning: Self.open(file, benchRoot: benchRoot))
            }
        }
    }

    func cancelPreload() {
        preloadTask?.cancel()
        preloadTask = nil
        preloadStamp = nil
        preloadWatchdog?.cancel()
        preloadWatchdog = nil
    }

    func commitOpened(_ opened: Opened?, stamp: Date?) {
        let now = Date.now
        let set = opened?.set
        let isLockedNow = set?.isLockedAt(now) == true
        openedStamp = .some(stamp)
        openedSet = set
        additions = isLockedNow ? KeyboardAdditions() : (opened?.additions ?? KeyboardAdditions())
        let activeKey = isLockedNow ? nil : opened?.key
        setKey = activeKey
        KeyboardThumbnails.shared.removeAll()
        KeyboardThumbnails.shared.setKey = activeKey
        #if DEBUG || PESTO_TEST_HOOKS
        KeyboardThumbnails.shared.benchRoot = opened?.benchRoot
        #endif
        predecodeTask?.cancel()
        predecodeTask = nil
        searchWarmTask?.cancel()
        searchWarmTask = nil
        let generation = KeyboardThumbnails.shared.currentGeneration
        if !isLockedNow, let opened {
            KeyboardThumbnails.shared.installPredecoded(opened.predecodedThumbnails, expectedGeneration: generation)
            model.loadingTheme = opened.menu.accent
            model.menu = opened.menu
            scheduleLockExpiryIfNeeded(at: now)
            if let activeKey {
                let entries = opened.menu.entries(for: .all)
                #if DEBUG || PESTO_TEST_HOOKS
                let activeBenchRoot = opened.benchRoot
                #else
                let activeBenchRoot: URL? = nil
                #endif
                predecodeTask = Task { [weak self] in
                    await KeyboardThumbnails.shared.predecodeInParallel(
                        for: entries,
                        key: activeKey,
                        benchRoot: activeBenchRoot,
                        expectedGeneration: generation
                    ) { [weak self] in
                        self?.model.thumbnailPredecodeRevision &+= 1
                    }
                }
            }
            let menuToWarm = opened.menu
            searchWarmTask = Task.detached(priority: .utility) {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                menuToWarm.warmSearchIndex()
            }
        } else {
            showSet()
        }
        model.mediaReloadRevision &+= 1
        model.isLoadingClips = false
        applyMenu()
        #if DEBUG || PESTO_TEST_HOOKS
        let isBenchSandbox = opened?.benchRoot != nil
        capture.start(settings: (isLockedNow || isBenchSandbox) ? .off : (set?.capture ?? .off))
        recordBenchOpenIfNeeded(opened: opened)
        #else
        capture.start(settings: isLockedNow ? .off : (set?.capture ?? .off))
        #endif
    }

    /// Saved once: the chip goes until the person selects something else.
    func saveSelection(_ text: String) {
        #if DEBUG || PESTO_TEST_HOOKS
        if KeyboardThumbnails.shared.benchRoot != nil || KeyboardBenchSandbox.activeDirectory != nil { return }
        #endif
        guard hasFullAccess else { return }
        savedSelection = text
        model.selection = nil
        capture.save(selection: text)
    }

    /// Shown at once and kept in the sealed additions file, so a switch to another keyboard and back still shows it.
    /// Under the History Lock the keyboard saves into the inbox but keeps and shows nothing.
    func add(_ addition: KeyboardAddition) {
        #if DEBUG || PESTO_TEST_HOOKS
        if KeyboardThumbnails.shared.benchRoot != nil || KeyboardBenchSandbox.activeDirectory != nil { return }
        #endif
        guard isAppearing, let openedSet, !openedSet.isLockedAt(.now), let setKey else { return }
        additions = additions.adding(addition)
        showSet()
        applyMenu()
        let snapshot = additions
        let previous = additionsWrite
        additionsWrite = Task.detached(priority: .utility) {
            await previous?.value
            do {
                try KeyboardAdditionsFile.current?.write(snapshot, setKey: setKey)
            } catch {
                Self.logger.error("Keeping a saved copy failed: \(String(describing: error), privacy: .public)")
            }
        }
    }
}
