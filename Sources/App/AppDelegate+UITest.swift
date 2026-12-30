// SPDX-License-Identifier: MIT
import AppKit
import CoreGraphics
import os
import PestoCore
import SwiftData

extension AppDelegate {
    /// A UI-test app is a regular app so XCUITest can see and drive its windows; Pesto proper is a
    /// menu-bar accessory.
    static var baseActivationPolicy: NSApplication.ActivationPolicy {
        LaunchMode.current == .uiTest ? .regular : .accessory
    }

    func presentQuickMenu(near cursorRect: NSRect) {
        guard !appState.isHistoryLockedNow() else { return showOverlay() }
        quickMenuController.show(
            near: cursorRect,
            onSelect: { [weak self] item, chosen in
                guard let self else { return }
                self.appState.pasteCoordinator.focusRestoration.capture()
                self.runPasteTask(.quickMenu) { delegate in
                    await delegate.executeExpandedPaste(from: chosen, of: item)
                }
                self.deleteIfExpired(item)
            },
            onDismiss: {}
        )
    }

    /// Timestamps the termination callbacks in the command log, so a UI test can tell a slow app from a slow
    /// process reaper.
    func recordTermination(_ event: String) {
        guard LaunchMode.current == .uiTest else { return }
        UITestSupport.appendCommandLog("\(event) \(Date().timeIntervalSince1970)", in: AppPaths.supportDirectory)
    }

    #if DEBUG || PESTO_TEST_HOOKS
    func startUITestHarness() {
        // A spring's tail or a highlight that fades out makes a screenshot and an "exists" wait depend on frame timing;
        // a test that is about motion passes -UITestMotion.
        if !CommandLine.arguments.contains("-UITestMotion") { Motion.reduceMotionOverride = true }
        let configuration = RuntimeConfiguration.current
        let measuresSyncIdle = ProcessInfo.processInfo.environment["PESTO_UITEST_MEASURE_SYNC_IDLE"] == "1"
        showMarketingBackdropIfRequested()
        if !measuresSyncIdle { startUITestCommandPolling() }
        if configuration.seed == .realistic {
            SourceIconCache.shared.installFixtureRecords(RealisticSeed.sourceApps)
        }
        #if DEBUG
        if configuration.seed == .marketing {
            SourceIconCache.shared.installFixtureRecords(MarketingSeed.sourceApps, drawingIcons: true)
        }
        if configuration.seed == .teaserDevices {
            SourceIconCache.shared.installFixtureRecords(TeaserDevicesSeed.sourceApps)
        }
        #endif
        let directory = AppPaths.supportDirectory
        // Seed only a fresh working directory: a relaunch within one test must see the persisted state.
        let previous = UITestSupport.readyMarker(in: directory)
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(UITestSupport.readyFileName))
        Task { @MainActor in
            do {
                let seeded: Int = if let previous {
                    previous.seededCount
                } else {
                    try await seedForUITest(configuration.seed)
                }
                if ProcessInfo.processInfo.environment["PESTO_UITEST_BACKUP_FIXTURE"] == "1",
                   let container = appState.historyContainer
                {
                    let folder = directory.appendingPathComponent("Daily Backups", isDirectory: true)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let service = AutoBackupService(
                        container: container, keyStore: BackupKeyStore(secrets: InMemorySecretStore()),
                        deviceID: { "ui-test-mac" }, macName: { "MacBook Air" }
                    )
                    AutoBackupHolder.service = service
                    _ = try await service.enable(passphrase: nil, folder: folder, includeSensitive: false)
                }
                if measuresSyncIdle, let sync = appState.syncController {
                    await sync.turnOn()
                    if case .upToDate = sync.status, sync.isWatchingFolder {
                        UITestSupport.appendCommandLog("idle benchmark sync ready", in: directory)
                    } else {
                        Self.logger.error("Idle benchmark could not start sync")
                    }
                }
                try UITestSupport.markReady(seededCount: seeded, in: directory)
                scheduleShelfPrewarm()
            } catch {
                Self.logger.error("UI-test setup failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func installSharedSeed(_ profile: SeedProfile, service: StorageService) async throws -> Int? {
        guard let container = appState.historyContainer else { return nil }
        if profile == .realistic {
            let count = RealisticSeed.resolvedCount(defaultCount: RealisticSeed.macCount)
            return try await RealisticSeed.install(
                container: container, service: service, count: count, showsRemoteOrigin: false
            )
        }
        #if DEBUG
        switch profile {
        case .marketing:
            return try await MarketingSeed.install(opening: .asked, container: container, service: service)
        case .teaserDevices:
            return try await TeaserDevicesSeed.install(container: container, service: service)
        default:
            return nil
        }
        #else
        return nil
        #endif
    }

    private func seedForUITest(_ profile: SeedProfile) async throws -> Int {
        guard let service = storageService else { return 0 }
        if let seeded = try await installSharedSeed(profile, service: service) { return seeded }
        var seeded = 0
        if profile == .pictures {
            for index in 0..<300 {
                let capture = SeedFixtures.pictureCapture(at: index)
                do {
                    try await service.ingest(capture)
                    seeded += 1
                } catch {
                    Self.logger.error("UI-test seed ingest failed: \(error.localizedDescription, privacy: .public)")
                }
            }
            await service.waitForBackgroundWork()
            await service.clearModelContext()
            return seeded
        }
        if profile == .imported { return await seedImported() }
        let captures = SeedFixtures.captures(for: profile)
        for (index, capture) in captures.enumerated() {
            do {
                let isSuggestionClip = profile == .suggestion && index == 0
                try await service.ingest(
                    capture,
                    preferredItemID: isSuggestionClip ? SeedFixtures.suggestionClipID : nil
                )
                seeded += 1
            } catch {
                Self.logger.error("UI-test seed ingest failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        // Pictures are judged after they are saved; a test must not start while a card is still covered.
        await service.waitForBackgroundWork()
        if profile == .marketing { await seedLegacyMarketingCollections() }
        if profile == .titledClips { titleSeededClips() }
        #if DEBUG
        if profile == .lunchRush { await seedLunchRush() }
        #endif
        if profile == .suggestion { await notePastesForSuggestion(service) }
        return seeded
    }

    private func notePastesForSuggestion(_ service: StorageService) async {
        for daysAgo in (0..<SeedFixtures.suggestionPasteCount).reversed() {
            _ = try? await service.notePasted(
                id: SeedFixtures.suggestionClipID, at: Date.now.addingTimeInterval(-Double(daysAgo) * 86_400)
            )
        }
    }

    /// ADR 0015: the link gets a title of the person's own beside its page title, and the card number a name.
    private func titleSeededClips() {
        guard let context = appState.historyContainer?.mainContext,
              let items = try? context.fetch(FetchDescriptor<ClipboardItem>()) else { return }
        let editor = appState.clipEditor(context: context)
        for item in items {
            switch item.displayPreviewText {
            case SeedFixtures.titledLinkText:
                editor.edit(item) {
                    $0.customTitle = SeedFixtures.personTitleOfLink
                    $0.ogTitle = SeedFixtures.pageTitleOfLink
                    $0.ogSiteName = "Apple Developer"
                    $0.linkPreviewFetched = true
                }
            case _ where item.sensitivityRaw != nil:
                editor.edit(item) { $0.customTitle = SeedFixtures.personTitleOfSecret }
            default: break
            }
        }
    }

    /// Watches the command queue directory via kernel kqueue (`DispatchSourceFileSystemObject`) so benchmarks avoid
    /// 50 Hz `contentsOfDirectory` polling overhead while still reacting immediately to incoming commands.
    private func startUITestCommandPolling() {
        uiTestCommandSource?.cancel()
        uiTestCommandSource = nil
        uiTestCommandTimer?.invalidate()
        uiTestCommandTimer = nil

        let directory = AppPaths.supportDirectory
        let commandsURL = directory.appendingPathComponent(UITestCommandQueue.directoryName, isDirectory: true)
        try? FileManager.default.createDirectory(at: commandsURL, withIntermediateDirectories: true)

        let drainCommands: @MainActor () -> Void = { [weak self] in
            for command in UITestCommandQueue.drain(in: directory) {
                UITestSupport.appendCommandLog("received \(command.rawValue)", in: directory)
                self?.perform(command)
            }
        }

        let descriptor = open(commandsURL.path, O_EVTONLY | O_CLOEXEC)
        if descriptor >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: descriptor, eventMask: .write, queue: .main
            )
            source.setEventHandler {
                MainActor.assumeIsolated { drainCommands() }
            }
            source.setCancelHandler {
                close(descriptor)
            }
            source.resume()
            uiTestCommandSource = source
        }

        // Drain after attaching the kqueue watcher so commands written during startup are never lost.
        drainCommands()

        // Low-frequency fallback sweep (2 Hz when kqueue is active, 5 Hz otherwise) in case the runner recreates
        // the commands directory or coalesces events before the descriptor was attached.
        let fallbackInterval: TimeInterval = descriptor >= 0 ? 0.5 : 0.2
        uiTestCommandTimer = Timer.scheduledTimer(withTimeInterval: fallbackInterval, repeats: true) { _ in
            MainActor.assumeIsolated { drainCommands() }
        }
    }

    private func perform(_ command: UITestCommand) {
        if let bench = UITestBenchRequest(command) {
            appState.uiTestBench = bench
            return
        }
        if performPresentationCommand(command) { return }
        switch command {
        case .toggleHideContents: statusToggleContentHidden()
        case .walkShelfToEnd: appState.uiTestWalkRequest += 1
        case .showToast: toastController.show(.manualPaste(.pressCommandV), holds: true)
        case .setAppearanceDark:
            AppDefaults.store.set("dark", for: Setting.appearanceMode)
            applyAppearance()
        case .setAppearanceLight:
            AppDefaults.store.set("light", for: Setting.appearanceMode)
            applyAppearance()
        case .stackUserPaste: stackUserPasted()
        case .setAccessibilityTrusted:
            AccessibilityAccess.setUITestOverride(.trusted)
            appState.recheckAccessibility()
        case .setAccessibilityDenied:
            AccessibilityAccess.setUITestOverride(.denied)
            appState.recheckAccessibility()
        default: break
        }
    }

    private func deleteFocusedClipForUITest() {
        guard let id = appState.focusedClipID, let storageService else { return }
        Task {
            do { try await storageService.deleteItems(ids: [id], reason: .merged) } catch {
                Self.logger.error("UI-test deletion failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func performPresentationCommand(_ command: UITestCommand) -> Bool {
        switch command {
        case .showOverlay: showOverlay()
        case .checkShelfVisibility: recordShelfVisibility()
        case .checkMenuBarIcon: recordMenuBarIconVisibility()
        case .hideOverlay: hideOverlay()
        case .showQuickMenu: presentQuickMenu(near: NSRect(x: 600, y: 500, width: 2, height: 18))
        case .togglePinnedWindow: togglePinnedWindow()
        case .lockHistory: statusLockHistory()
        case .deleteFocusedClip: deleteFocusedClipForUITest()
        default: return performWindowCommand(command)
        }
        return true
    }

    private func performWindowCommand(_ command: UITestCommand) -> Bool {
        switch command {
        case .openSettings: openSettingsWindow()
        case .openSettingsAtData:
            appState.pendingSettingsSection = SettingsSection.data.rawValue
            openSettingsWindow()
        case .showOnboarding: showOnboarding()
        case .openAbout: openAboutWindow()
        default: return false
        }
        return true
    }

    private func recordMenuBarIconVisibility() {
        UITestSupport.appendCommandLog(
            menuBarIconIsOnScreen ? UITestSupport.menuBarIconOnScreenLine : UITestSupport.menuBarIconLeftOutLine,
            in: AppPaths.supportDirectory
        )
    }

    private func recordShelfVisibility() {
        guard let shelf = overlayWindowController?.overlayWindow, shelf.isVisible, shelf.alphaValue > 0 else { return }
        let windowList = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
        guard let windows = windowList as? [[String: Any]] else { return }
        let visible = windows.contains { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue == shelf.windowNumber }
        guard visible else { return }
        UITestSupport.appendCommandLog("shelf is on screen", in: AppPaths.supportDirectory)
    }

    /// XCUITest hook: `--show-overlay` delays 1.5 s then opens the overlay so the
    /// pasteboard watcher has time to ingest content written by the test host.
    func scheduleTestOverlayIfNeeded() {
        guard CommandLine.arguments.contains("--show-overlay") else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1500))
            self.showOverlay()
        }
    }
    #else
    func startUITestHarness() {}
    func scheduleTestOverlayIfNeeded() {}
    #endif
}
