// SPDX-License-Identifier: MIT
import AppKit
import os
import PestoCore
import PestoCoreNetworking
import Synchronization

extension AppDelegate {
    func startPasteboardWatcher() {
        ExclusionAllowances().clear()
        removeKeptConcealedCopies(from: nil)
        reviewAllowances()
        let watcher = PasteboardWatcher(exclusionRules: currentExclusionRules(), ownWrites: appState.ownWrites)
        appState.pasteboardWatcher = watcher
        let stats = PrivacyStatsStore()
        let evidence = UsageEvidenceStore()
        appState.startLockWatchdog()
        if let service = storageService {
            appState.privacySnapshot = { try? await service.privacySnapshot() }
            appState.commandBarSuggestions = { try? await service.commandBarSuggestions() }
            appState.clearEverything = { [weak self] in
                self?.appState.cancelActiveStack?()
                self?.appState.pendingImageCompanion = nil
                await self?.appState.libraryImport.stopAndWait()
                ThumbnailCache.shared.clear()
                ThumbnailService.clearAll()
                LinkPreviewCache.shared.clear()
                ColorStringDetector.clearCache()
                MetaRowPlanner.clearCache()
                AnimatedGIFClock.shared.clearFrames()
                self?.appState.historyStore?.dropSearchText()
                self?.appState.dismissUndoOffer()
                self?.appState.dismissExcludedCopyNotice()
                QuickLookPreviewController.sweepStaleTempFiles()
                self?.appState.clearShelfSuggestions()
                let savedSyncMarks = self?.appState.syncController?.snapshotHighWater()
                let removed = try await service.clearEverything()
                if let savedSyncMarks { self?.appState.syncController?.resealHighWater(savedSyncMarks) }
                await self?.rewriteWidgetAfterClear()
                return removed
            }
        }
        let storage = storageService
        let state = appState
        let append = appendCoordinator
        let noticeHandler = makeExcludedNoticeHandler()
        wireExcludedCopyKeep(watcher: watcher)
        watcherTask = Task.detached(priority: .utility) {
            await watcher.onBlocked { reason in
                stats.record(reason)
                if reason == .remoteCopy { evidence.record(.remoteCopySkipped) }
            }
            await watcher.onExcludedNotice(noticeHandler)
            if let storage {
                let pipeline = CapturePipeline(
                    storage: storage, appendMode: append,
                    didStore: {
                        await SoundEffects.play(.copy)
                        await state.clipWasStored()
                    },
                    didRefuse: { await state.showUserMessage($0) }
                )
                await watcher.onCapture { await pipeline.handle($0) }
            }
            // Start only after `onCapture` and `onBlocked` are registered so the first copy after launch or Welcome
            // can never race ahead of the capture handler.
            guard !Task.isCancelled else { return }
            await watcher.start(adaptive: true)
        }
        applyDoubleCopySetting()
    }

    private func makeExcludedNoticeHandler() -> @Sendable (ExcludedCopyNotice?) -> Void {
        let state = appState
        return { [weak self] notice in
            let seq = state.nextExcludedCopySequence()
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard let notice else {
                    state.setExcludedCopyNotice(nil, sequence: seq)
                    return
                }
                guard !state.refusesHistoryChanges,
                      !self.isContentCoveredNow,
                      !state.isCapturingPaused,
                      notice.isCurrent(changeCount: AppPasteboard.reader.changeCount) else { return }
                state.setExcludedCopyNotice(notice, sequence: seq)
            }
        }
    }

    private func wireExcludedCopyKeep(watcher: PasteboardWatcher) {
        let state = appState
        state.keepExcludedCopyAction = { [weak self, weak watcher, weak state] notice in
            guard let self, let state else { return }
            state.dismissExcludedCopyNotice()
            guard !state.isHistoryLockedNow(),
                  !self.isContentCoveredNow,
                  !state.isCapturingPaused,
                  notice.isCurrent(changeCount: AppPasteboard.reader.changeCount),
                  let watcher else { return }
            _ = await watcher.keepCurrentNonConcealedCopy(expectedChangeCount: notice.changeCount)
        }
    }

    func applyDoubleCopySetting() {
        let wanted = DoubleCopyPolicy.shouldObserveKeystrokes(
            enabled: AppDefaults.store.value(for: Setting.doubleCopyAppend),
            systemIntegrations: LaunchMode.current.usesSystemIntegrations
        )
        if wanted, doubleCopyMonitor == nil {
            installDoubleCopyMonitor()
        } else if wanted, let monitor = doubleCopyMonitor,
                  DoubleCopyPolicy.needsReinstall(
                      installedWhileTrusted: doubleCopyMonitorWasTrusted, trustedNow: AccessibilityAccess.isTrusted
                  )
        {
            NSEvent.removeMonitor(monitor)
            installDoubleCopyMonitor()
        } else if !wanted, let monitor = doubleCopyMonitor {
            NSEvent.removeMonitor(monitor)
            doubleCopyMonitor = nil
            removeDoubleCopyLayoutObserver()
        }
    }

    func toggleCapture() async {
        guard let watcher = appState.pasteboardWatcher else { return }
        await watcher.togglePause()
        appState.isCapturingPaused = await watcher.isPaused
    }

    func currentExclusionRules() -> ExclusionRules {
        ExclusionRules.fromSettings()
    }

    func applyIntegrationSettings() {
        applyDoubleCopySetting()
        applyScreenShareSetting()
        applyStatusItemVisibility()
        reviewLiveSettings()
    }

    var isContentCoveredNow: Bool {
        appState.isContentCovered(screenSharingPrivacy: AppDefaults.store.value(for: Setting.screenSharingPrivacy))
    }

    func refreshContentCoverSurfaces() {
        let covered = isContentCoveredNow
        stackHUDController.setContentCovered(covered)
        if covered {
            appState.welcomePractice.startOver()
            appState.dismissExcludedCopyNotice()
            LastItemStore.clear()
        }
        if let service = storageService {
            let previous = coverSyncTask
            coverSyncTask = Task {
                await previous?.value
                await service.setContentCovered(covered)
            }
        }
        if let keeper = widgetKeeper {
            Task { await keeper.stateMayHaveChanged() }
        }
    }

    /// The detector looks every 3 seconds; a window about to show clips does not wait for its next look.
    func lookForScreenShare() {
        if screenShareDetector.isRunning { screenShareDetector.pollOnce() }
    }

    func applyScreenShareSetting() {
        defer { refreshContentCoverSurfaces() }
        guard LaunchMode.current.usesSystemIntegrations else { return }
        let wanted = AppDefaults.store.value(for: Setting.screenSharingPrivacy)
        if wanted, !screenShareDetector.isRunning {
            screenShareDetector.onStateChange = { [weak self] isSharing in
                self?.appState.isScreenBeingShared = isSharing
            }
            appState.onShareEndedByPerson = { [weak self] in self?.screenShareDetector.personEndedShare() }
            appState.onShelfClosedForShare = { [weak self] in self?.screenShareDetector.shelfClosed() }
            screenShareDetector.start()
        } else if !wanted, screenShareDetector.isRunning {
            screenShareDetector.stop()
            appState.isScreenBeingShared = false
        }
    }

    private func installDoubleCopyMonitor() {
        // Look up C in the active keyboard layout (QWERTY = 8, Dvorak = 31, etc.), refreshing when the layout
        // changes. The global monitor callback fires on an arbitrary thread; the coordinator is an actor.
        let coordinator = appendCoordinator
        let copyKeyCode = OSAllocatedUnfairLock(initialState: Self.currentCopyKeyCode())
        doubleCopyMonitorWasTrusted = AccessibilityAccess.isTrusted
        doubleCopyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
            let expected = copyKeyCode.withLock { $0 }
            guard DoubleCopyPolicy.isCopyKeystroke(
                keyCode: event.keyCode, modifiers: event.modifierFlags, copyKeyCode: expected
            ) else { return }
            Task { await coordinator.markCopy() }
        }
        removeDoubleCopyLayoutObserver()
        doubleCopyLayoutObserver = NotificationCenter.default.addObserver(
            forName: NSTextInputContext.keyboardSelectionDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                let updated = Self.currentCopyKeyCode()
                copyKeyCode.withLock { $0 = updated }
            }
        }
    }

    private func removeDoubleCopyLayoutObserver() {
        if let observer = doubleCopyLayoutObserver {
            NotificationCenter.default.removeObserver(observer)
            doubleCopyLayoutObserver = nil
        }
    }

    private static func currentCopyKeyCode() -> UInt16 {
        UInt16(KeyboardLayoutKeyCode.current(for: "c") ?? CGKeyCode(DoubleCopyPolicy.ansiKeyCodeForC))
    }
}

/// What `reviewAllowances` remembers between looks.
@MainActor
final class AllowanceReview {
    var last: [String: Date] = [:]
    var timer: Timer?
}

extension AppDelegate {
    /// What a change in preferences must act on at once, not at the next time the shelf opens.
    @MainActor
    func reviewLiveSettings() {
        reviewAllowances()
        // Switching the history lock off must unlock now, or the menu-bar icon stays a lock until the next shelf.
        if appState.isHistoryLocked, !AppDefaults.store.value(for: Setting.biometricLockEnabled) {
            appState.checkAndApplyBiometricLock()
        }
    }

    /// A kept password-manager copy lives as long as the allowance that let it in (ADR 0004). Looks at which
    /// allowances ended since the last look, removes those apps' copies, and sets a timer for the next end.
    @MainActor
    func reviewAllowances() {
        let current = ExclusionAllowances().active()
        let ended = ExclusionAllowances.ended(from: allowanceReview.last, to: current)
        allowanceReview.last = current
        allowanceReview.timer?.invalidate()
        allowanceReview.timer = nil
        if let next = current.values.filter({ $0 < .distantFuture }).min() {
            let delay = max(next.timeIntervalSinceNow, 0) + 1
            allowanceReview.timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.reviewAllowances() }
            }
        }
        if !ended.isEmpty { removeKeptConcealedCopies(from: ended) }
    }

    /// Nil means every kept copy: no allowance survives a launch.
    func removeKeptConcealedCopies(from apps: Set<String>?) {
        guard let service = storageService else { return }
        Task {
            do {
                let removed = try await service.removeKeptConcealedCopies(from: apps)
                guard removed > 0 else { return }
                await AutoBackupSettings().lowerBaseline(by: removed, remaining: (try? service.clipCount()) ?? 0)
            } catch {
                Self.logger.error("Removing kept copies failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Fetches the GIF behind a browser's Copy Image, under `LinkPreviewPolicy.mayFetchGIF` (ADR 0005).
    func makeRemoteGIFFetcher() -> @Sendable (URL) async -> Data? {
        RemoteGIFFetcher.make(isHistoryLocked: { [appState] in await MainActor.run { appState.isHistoryLockedNow() } })
    }

    func makeRemoteGIFOutcomeFetcher() -> @Sendable (URL) async -> RemoteGIFOutcome {
        RemoteGIFFetcher.makeOutcome(
            isHistoryLocked: { [appState] in await MainActor.run { appState.isHistoryLockedNow() } }
        )
    }

    func flushPendingShutdownWrites() {
        appState.storageService?.learnedRules.waitForWrites()
        LinkPreviewCache.shared.flush()
    }
}
