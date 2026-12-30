// SPDX-License-Identifier: MIT
import CryptoKit
#if DEBUG || PESTO_TEST_HOOKS
import Darwin
#endif
import os
import PestoExtensionCore
import PestoMobileUI
import SwiftUI
import Synchronization
import UIKit
import UniformTypeIdentifiers

/// Pesto's optional keyboard (ADR 0022). It types numbers and punctuation into the app, and with Full Access
/// inserts the clips of the sealed quick-insert set that AutoFill reads too; its search page's letters type only into
/// its own field. It never opens the store, the history key or the inbox's private key and makes no network request.
/// Only `KeyboardClipboardCapture` reads the general pasteboard, and only what the person chose to save (ADR 0022).
final class KeyboardViewController: UIInputViewController {
    nonisolated static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "Keyboard")

    let model = KeyboardModel()
    private var appearance = KeyboardAppearanceStyle()
    private var hostingController: UIHostingController<KeyboardRootView>?
    private var heightConstraint: NSLayoutConstraint?
    let capture = KeyboardClipboardCapture()
    var openedSet: QuickInsertSet?
    /// What the keyboard saved that Pesto has not taken yet, and the set's key it is sealed under (ADR 0022).
    var additions = KeyboardAdditions()
    /// The selection just saved, so its chip does not come back for the same text.
    var savedSelection: String?
    var setKey: SymmetricKey?
    private var noticeTask: Task<Void, Never>?
    /// The last write of the additions file; each write waits for the one before, so an older list never lands last.
    var additionsWrite: Task<Void, Never>?
    var isAppearing = false
    private var isShown = false
    private var darwinObserverToken: UInt64?
    private var loadingStamp: Date??
    private var loadTask: Task<Void, Never>?
    var preloadTask: Task<Opened?, Never>?
    var preloadStamp: Date??
    var preloadWatchdog: Task<Void, Never>?
    var predecodeTask: Task<Void, Never>?
    var searchWarmTask: Task<Void, Never>?
    private var lockExpiryTask: Task<Void, Never>?
    /// Cached size override read on appearance / set reload rather than on every text change (ADR 0022).
    private var cachedSizeRecord: KeyboardSizeStore.Record?
    var loadSizeRecord: () -> KeyboardSizeStore.Record? = { KeyboardSizeStore.current?.load() }
    /// The file's modification date when the set was last opened: the outer optional says whether it was opened at
    /// all since the keyboard appeared.
    var openedStamp: Date??
    #if DEBUG || PESTO_TEST_HOOKS
    static var benchOpenCount = 0
    nonisolated static let liveVCCountStorage = Mutex<Int>(0)
    static var liveVCCount: Int {
        liveVCCountStorage.withLock { $0 }
    }

    private var didCountLiveVC = false
    var benchViewDidLoadMs: Double = 0
    var benchAppearStartNanos: UInt64 = 0
    var benchFirstRenderInterval: PerfInterval?
    #endif

    override func loadView() {
        let keyboardView = KeyboardInputView(frame: .zero, inputViewStyle: .keyboard)
        keyboardView.allowsSelfSizing = true
        inputView = keyboardView
    }

    override func viewDidLoad() {
        #if DEBUG || PESTO_TEST_HOOKS
        let loadStart = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        #endif
        super.viewDidLoad()
        #if DEBUG || PESTO_TEST_HOOKS
        if !didCountLiveVC {
            didCountLiveVC = true
            Self.liveVCCountStorage.withLock { $0 += 1 }
        }
        #endif
        if hasFullAccess {
            cachedSizeRecord = loadSizeRecord()
            if let record = cachedSizeRecord {
                model.keyboardSize = record.size
                if let theme = record.theme { model.loadingTheme = theme }
            }
            startPreloadIfPossible()
        }
        attachHostIfNeeded()
        setUpCapture()

        // Without an explicit height the hosted view reports none and the keyboard collapses to nothing.
        let height = view.heightAnchor.constraint(equalToConstant: currentHeight)
        height.priority = .required - 1
        height.isActive = true
        heightConstraint = height
        updateHeightIfNeeded()
        registerForTraitChanges([
            UITraitHorizontalSizeClass.self,
            UITraitVerticalSizeClass.self
        ]) { (controller: Self, _) in
            controller.updateHeightIfNeeded()
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (controller: Self, _) in
            controller.followHostAppearance()
        }
        #if DEBUG || PESTO_TEST_HOOKS
        benchViewDidLoadMs = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - loadStart) / 1_000_000.0
        #endif
    }

    override func viewWillAppear(_ animated: Bool) {
        #if DEBUG || PESTO_TEST_HOOKS
        benchFirstRenderInterval?.end()
        benchAppearStartNanos = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        benchFirstRenderInterval = PerfSignposts.keyboard.begin("firstRender")
        #endif
        super.viewWillAppear(animated)
        attachHostIfNeeded()
        isAppearing = true
        preloadWatchdog?.cancel()
        preloadWatchdog = nil
        registerForQuickInsertUpdates()
        if hasFullAccess, cachedSizeRecord == nil {
            cachedSizeRecord = loadSizeRecord()
        }
        if let record = cachedSizeRecord {
            model.keyboardSize = record.size
            if let theme = record.theme { model.loadingTheme = theme }
        }
        model.isLoadingClips = hasFullAccess && openedStamp == nil
        followHostAppearance()
        refresh()
        updateHeightIfNeeded()
    }

    private func followHostAppearance() {
        let requested = textDocumentProxy.keyboardAppearance
        let isDark = appearance.resolve(
            requested: requested, screen: view.window?.screen.traitCollection.userInterfaceStyle,
            inherited: traitCollection.userInterfaceStyle, isShown: isShown
        )
        let style = KeyboardAppearanceStyle.style(isDark: isDark)
        if view.overrideUserInterfaceStyle != style { view.overrideUserInterfaceStyle = style }
        if model.appearanceIsDark != isDark { model.appearanceIsDark = isDark }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isShown = true
        followHostAppearance()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        #if DEBUG || PESTO_TEST_HOOKS
        benchFirstRenderInterval?.end()
        benchFirstRenderInterval = nil
        benchAppearStartNanos = 0
        #endif
        isAppearing = false
        isShown = false
        unregisterForQuickInsertUpdates()
        cancelPreload()
        cancelLoad()
        predecodeTask?.cancel()
        predecodeTask = nil
        searchWarmTask?.cancel()
        searchWarmTask = nil
        lockExpiryTask?.cancel()
        lockExpiryTask = nil
        capture.stop()
    }

    isolated deinit {
        #if DEBUG || PESTO_TEST_HOOKS
        if didCountLiveVC {
            Self.liveVCCountStorage.withLock { $0 -= 1 }
        }
        #endif
        unregisterForQuickInsertUpdates()
        preloadTask?.cancel()
        preloadWatchdog?.cancel()
        predecodeTask?.cancel()
        searchWarmTask?.cancel()
    }

    private func attachHostIfNeeded() {
        guard hostingController == nil else { return }
        let host = UIHostingController(rootView: KeyboardRootView(model: model, keys: makeKeys(), controller: self))
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        hostingController = host
    }

    private func detachHost() {
        guard let host = hostingController else { return }
        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
        hostingController = nil
    }

    private func purgeDecryptedCaches(clearKey: Bool = false) {
        KeyboardThumbnails.shared.removeAll()
        if clearKey {
            KeyboardThumbnails.shared.setKey = nil
            #if DEBUG || PESTO_TEST_HOOKS
            KeyboardThumbnails.shared.benchRoot = nil
            #endif
        }
        AppIconImages.removeAll()
        CardSpecimen.clearCache()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        predecodeTask?.cancel()
        predecodeTask = nil
        searchWarmTask?.cancel()
        searchWarmTask = nil
        purgeDecryptedCaches()
        model.menu.clearSearchIndex()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // A keyboard process can stay warm in the background: keep no opened clips in it (ADR 0022).
        cancelPreload()
        predecodeTask?.cancel()
        predecodeTask = nil
        searchWarmTask?.cancel()
        searchWarmTask = nil
        detachHost()
        model.menu.clearSearchIndex()
        model.menu = KeyboardMenu(hasFullAccess: false) { nil }
        model.keyboardSize = .system
        model.loadingTheme = .brand
        model.selection = nil
        savedSelection = nil
        cachedSizeRecord = nil
        model.closeSearch()
        purgeDecryptedCaches(clearKey: true)
        openedStamp = nil
        openedSet = nil
        additions = KeyboardAdditions()
        setKey = nil
        noticeTask?.cancel()
        model.captureNotice = nil
        appearance.reset()
        view.overrideUserInterfaceStyle = .unspecified
        model.appearanceIsDark = nil
    }

    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        followHostAppearance()
        refresh(checkSetFile: true)
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        followHostAppearance()
        // Keystrokes do no file I/O: only check expired lock and update selection/height in memory.
        refresh(checkSetFile: false)
    }

    private var currentHeight: CGFloat {
        model.keyboardHeight(
            isRegular: traitCollection.horizontalSizeClass == .regular,
            isLandscape: traitCollection.verticalSizeClass == .compact
        )
    }

    private func updateHeightIfNeeded() {
        let target = currentHeight
        if inputView?.allowsSelfSizing != true {
            inputView?.allowsSelfSizing = true
        }
        guard let heightConstraint else { return }
        if heightConstraint.constant != target { heightConstraint.constant = target }
        if !heightConstraint.isActive { heightConstraint.isActive = true }
    }

    /// Opens the set again only when the app has rewritten it since, so moving between text fields does not decrypt
    /// it each time; the person may switch to Pesto, pin a clip and come back without this process ending.
    private func refresh(checkSetFile: Bool = true) {
        guard isAppearing else { return }
        let needsSwitch = needsInputModeSwitchKey
        if model.showsGlobeKey != needsSwitch { model.showsGlobeKey = needsSwitch }
        defer {
            // Full Access taken away or the set emptied while searching, or with a search kept on the shelf: there is
            // nothing left to search.
            if model.isSearching || model.shelfFilter != nil, model.menu.state != .ready {
                model.closeSearch()
                updateHeightIfNeeded()
            }
        }
        guard hasFullAccess, LaunchMode.current != .hostedTests else {
            cancelPreload()
            cancelLoad()
            predecodeTask?.cancel()
            predecodeTask = nil
            searchWarmTask?.cancel()
            searchWarmTask = nil
            lockExpiryTask?.cancel()
            lockExpiryTask = nil
            capture.cancelPending()
            model.menu.clearSearchIndex()
            model.menu = KeyboardMenu(hasFullAccess: false) { nil }
            model.keyboardSize = .system
            model.loadingTheme = .brand
            model.selection = nil
            cachedSizeRecord = nil
            purgeDecryptedCaches(clearKey: true)
            openedStamp = nil
            openedSet = nil
            additions = KeyboardAdditions()
            setKey = nil
            updateHeightIfNeeded()
            return
        }
        if checkSetFile {
            #if DEBUG || PESTO_TEST_HOOKS
            let benchRoot = KeyboardBenchSandbox.activeDirectory
            let file = benchRoot.map(QuickInsertFile.init(root:)) ?? QuickInsertFile.current
            #else
            let benchRoot: URL? = nil
            let file = QuickInsertFile.current
            #endif
            let stamp = file?.modificationDate
            if openedStamp != .some(stamp), loadingStamp != .some(stamp) {
                if cachedSizeRecord == nil || openedStamp != nil {
                    cachedSizeRecord = loadSizeRecord()
                }
                loadClips(file, stamp: stamp, benchRoot: benchRoot)
            } else if openedSet?.isLockedAt(.now) == true, model.menu.state != .locked {
                handleLockExpired()
            }
        } else if openedSet?.isLockedAt(.now) == true, model.menu.state != .locked {
            handleLockExpired()
        }
        applyMenu()
    }

    private func loadClips(_ file: QuickInsertFile?, stamp: Date?, benchRoot: URL? = nil) {
        cancelLoad()
        let hadClips = openedSet != nil
        model.isLoadingClips = !hadClips
        if !hadClips {
            model.menu = KeyboardMenu(hasFullAccess: true) { nil }
        }
        loadingStamp = .some(stamp)
        // A reload reads the additions file, so it waits for a write still in flight or the next add overwrites it.
        let pendingWrite = additionsWrite
        let reusablePreload = (preloadStamp == .some(stamp) && pendingWrite == nil) ? preloadTask : nil
        if reusablePreload != nil { preloadTask = nil }
        cancelPreload()
        loadTask = Task { [weak self] in
            let opened: Opened?
            if let reusablePreload {
                opened = await withTaskCancellationHandler {
                    await reusablePreload.value
                } onCancel: {
                    reusablePreload.cancel()
                }
            } else {
                await pendingWrite?.value
                let detached = Task.detached(priority: .userInitiated) {
                    file.flatMap { Self.open($0, benchRoot: benchRoot) }
                }
                opened = await withTaskCancellationHandler {
                    await detached.value
                } onCancel: {
                    detached.cancel()
                }
            }
            guard !Task.isCancelled, let self else { return }
            loadingStamp = nil
            loadTask = nil
            guard isAppearing, hasFullAccess else {
                model.isLoadingClips = false
                return
            }
            // Do not cache a transient open failure against `stamp` so the next focus/update retries cleanly.
            if file != nil, opened == nil {
                model.isLoadingClips = false
                if !hadClips {
                    showSet()
                    applyMenu()
                }
                return
            }
            commitOpened(opened, stamp: stamp)
        }
    }

    private func cancelLoad() {
        loadTask?.cancel()
        loadTask = nil
        loadingStamp = nil
        model.isLoadingClips = false
    }

    func applyMenu() {
        let resolvedSize: KeyboardSize = if let record = cachedSizeRecord,
                                            model.menu.setCreatedAt.map({ record.updatedAt >= $0 }) ?? true
        {
            record.size
        } else {
            model.menu.keyboardSize
        }
        if model.keyboardSize != resolvedSize {
            model.keyboardSize = resolvedSize
        }
        updateHeightIfNeeded()
        // Selected text is offered to save, read from the field each time; nothing of it is kept unless saved (ADR
        // 0022).
        let selection = KeyboardSelection.saveable(textDocumentProxy.selectedText)
        if selection != savedSelection { savedSelection = nil }
        let offered = selection == savedSelection ? nil : selection
        if model.selection != offered { model.selection = offered }
    }

    private func setUpCapture() {
        capture.finished = { [weak self] outcome in self?.captureFinished(outcome) }
    }

    func showSet() {
        let now = Date.now
        if openedSet?.isLockedAt(now) == true {
            additions = KeyboardAdditions()
            KeyboardThumbnails.shared.removeAll()
        }
        let shown = openedSet?.showing(additions.items, at: now)
        model.menu = KeyboardMenu(hasFullAccess: true, now: now) { shown }
        scheduleLockExpiryIfNeeded(at: now)
    }
}

extension KeyboardViewController {
    private func captureFinished(_ outcome: KeyboardClipboardCapture.Outcome) {
        let notice: KeyboardCaptureNotice
        switch outcome {
        case let .saved(copy):
            notice = .saved
            if let copy { add(copy) }
        case .needsPesto: notice = .needsPesto
        case .full: notice = .full
        case .notSaved: notice = .notSaved
        }
        model.captureNotice = notice
        UIAccessibility.post(notification: .announcement, argument: notice.announcement)
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(notice == .saved ? 1.5 : 4))
            guard !Task.isCancelled, let self, model.captureNotice == notice else { return }
            model.captureNotice = nil
        }
    }

    struct Opened {
        let set: QuickInsertSet?
        let additions: KeyboardAdditions
        let key: SymmetricKey?
        let menu: KeyboardMenu
        let predecodedThumbnails: [(UUID, KeyboardThumbnails.Picture)]
        #if DEBUG || PESTO_TEST_HOOKS
        var benchRoot: URL?
        var stageTimings: OpenStageTimings?
        #endif
    }
}

private extension KeyboardViewController {
    func makeKeys() -> KeyboardKeys {
        KeyboardKeys(
            insert: { [weak self] text in self?.textDocumentProxy.insertText(text) },
            deleteBackward: { [weak self] in self?.textDocumentProxy.deleteBackward() },
            switchKeyboard: { [weak self] in self?.advanceToNextInputMode() },
            relayout: { [weak self] in
                guard let self else { return }
                self.updateHeightIfNeeded()
            },
            setKeyboardSize: { [weak self] size in
                guard let self else { return }
                model.keyboardSize = size
                cachedSizeRecord = KeyboardSizeStore.Record(
                    size: size,
                    updatedAt: .now,
                    theme: cachedSizeRecord?.theme
                )
                updateHeightIfNeeded()
                guard hasFullAccess else { return }
                do {
                    try KeyboardSizeStore.current?.save(size)
                } catch {
                    Self.logger.error("Saving keyboard size failed: \(error.localizedDescription, privacy: .public)")
                }
            },
            // Opening Pesto needs Full Access on iOS 26 (ADR 0022); without it the keyboard says where the settings
            // are.
            openURL: hasFullAccess ? { [weak self] url in
                guard let self else { return }
                HostURLOpener.open(url, from: self)
            } : nil,
            saveSelection: { [weak self] text in self?.saveSelection(text) },
            adjustCaret: { [weak self] in self?.textDocumentProxy.adjustTextPosition(byCharacterOffset: $0) },
            documentID: { [weak self] in self?.textDocumentProxy.documentIdentifier ?? UUID() },
            didExpireLock: { [weak self] in self?.handleLockExpired() }
        )
    }

    func registerForQuickInsertUpdates() {
        guard darwinObserverToken == nil else { return }
        let token = KeyboardDarwinRegistry.register(self)
        darwinObserverToken = token
        let name = AppIdentity.quickInsertDidUpdateNotification as CFString
        guard let observer = UnsafeRawPointer(bitPattern: UInt(token)) else { return }
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), observer,
            { _, rawObserver, _, _, _ in
                guard let rawObserver else { return }
                let token = UInt64(UInt(bitPattern: rawObserver))
                guard let vc = KeyboardDarwinRegistry.controller(for: token) else { return }
                Task { @MainActor in vc.handleQuickInsertUpdatedNotification() }
            },
            name, nil, .deliverImmediately
        )
    }

    func unregisterForQuickInsertUpdates() {
        guard let token = darwinObserverToken else { return }
        darwinObserverToken = nil
        KeyboardDarwinRegistry.unregister(token)
        guard let observer = UnsafeRawPointer(bitPattern: UInt(token)) else { return }
        CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(), observer, nil, nil)
    }

    func handleQuickInsertUpdatedNotification() {
        guard isAppearing, hasFullAccess else { return }
        openedStamp = nil
        loadingStamp = nil
        refresh(checkSetFile: true)
    }
}

extension KeyboardViewController {
    func handleLockExpired() {
        lockExpiryTask?.cancel()
        lockExpiryTask = nil
        predecodeTask?.cancel()
        predecodeTask = nil
        searchWarmTask?.cancel()
        searchWarmTask = nil
        capture.stop()
        additions = KeyboardAdditions()
        setKey = nil
        model.selection = nil
        purgeDecryptedCaches(clearKey: true)
        showSet()
        model.closeSearch()
        model.isFillingSnippet = false
        updateHeightIfNeeded()
    }

    func scheduleLockExpiryIfNeeded(at now: Date) {
        lockExpiryTask?.cancel()
        lockExpiryTask = nil
        guard let expiresAt = openedSet?.expiresAt, openedSet?.isLockedAt(now) == false else { return }
        let delay = max(0, expiresAt.timeIntervalSince(now))
        lockExpiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, isAppearing else { return }
            handleLockExpired()
        }
    }
}
