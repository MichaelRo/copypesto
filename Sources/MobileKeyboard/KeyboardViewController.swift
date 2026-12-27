// SPDX-License-Identifier: MIT
import CryptoKit
import os
import PestoCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Pesto's optional keyboard (ADR 0022). It types numbers and punctuation into the app, and with Full Access
/// inserts the clips of the sealed quick-insert set that AutoFill reads too; its search page's letters type only into
/// its own field. It never opens the store, the history key or the inbox's private key and makes no network request.
/// Only `KeyboardClipboardCapture` reads the general pasteboard, and only what the person chose to save (ADR 0022).
final class KeyboardViewController: UIInputViewController {
    private nonisolated static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "Keyboard")

    private let model = KeyboardModel()
    private var appearance = KeyboardAppearanceStyle()
    private var heightConstraint: NSLayoutConstraint?
    private let capture = KeyboardClipboardCapture()
    private var openedSet: QuickInsertSet?
    /// What the keyboard saved that Pesto has not taken yet, and the set's key it is sealed under (ADR 0022).
    private var additions = KeyboardAdditions()
    /// The selection just saved, so its chip does not come back for the same text.
    private var savedSelection: String?
    private var setKey: SymmetricKey?
    private var noticeTask: Task<Void, Never>?
    /// The last write of the additions file; each write waits for the one before, so an older list never lands last.
    private var additionsWrite: Task<Void, Never>?
    private var isAppearing = false
    private var isShown = false
    private var isObservingSetUpdates = false
    private var loadingStamp: Date??
    private var loadTask: Task<Void, Never>?
    private var lockExpiryTask: Task<Void, Never>?
    /// Cached size override read on appearance / set reload rather than on every text change (ADR 0022).
    private var cachedSizeRecord: KeyboardSizeStore.Record?
    var loadSizeRecord: () -> KeyboardSizeStore.Record? = { KeyboardSizeStore.current?.load() }
    /// The file's modification date when the set was last opened: the outer optional says whether it was opened at
    /// all since the keyboard appeared.
    private var openedStamp: Date??

    override func loadView() {
        let keyboardView = KeyboardInputView(frame: .zero, inputViewStyle: .keyboard)
        keyboardView.allowsSelfSizing = true
        inputView = keyboardView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let keys = KeyboardKeys(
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
                cachedSizeRecord = KeyboardSizeStore.Record(size: size, updatedAt: .now)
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
        let host = UIHostingController(rootView: KeyboardRootView(model: model, keys: keys, controller: self))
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
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        isAppearing = true
        registerForQuickInsertUpdates()
        cachedSizeRecord = hasFullAccess ? loadSizeRecord() : nil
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
        isAppearing = false
        isShown = false
        unregisterForQuickInsertUpdates()
        cancelLoad()
        lockExpiryTask?.cancel()
        lockExpiryTask = nil
        capture.stop()
    }

    isolated deinit {
        unregisterForQuickInsertUpdates()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        KeyboardThumbnails.shared.removeAll()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // A keyboard process can stay warm in the background: keep no opened clips in it.
        model.menu = KeyboardMenu(hasFullAccess: false) { nil }
        model.keyboardSize = .system
        model.selection = nil
        savedSelection = nil
        cachedSizeRecord = nil
        model.closeSearch()
        KeyboardThumbnails.shared.removeAll()
        openedStamp = nil
        openedSet = nil
        additions = KeyboardAdditions()
        setKey = nil
        KeyboardThumbnails.shared.setKey = nil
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
        guard hasFullAccess else {
            cancelLoad()
            lockExpiryTask?.cancel()
            lockExpiryTask = nil
            capture.cancelPending()
            model.menu = KeyboardMenu(hasFullAccess: false) { nil }
            model.keyboardSize = .system
            model.selection = nil
            cachedSizeRecord = nil
            KeyboardThumbnails.shared.removeAll()
            openedStamp = nil
            updateHeightIfNeeded()
            return
        }
        if checkSetFile {
            let file = QuickInsertFile.current
            let stamp = file?.modificationDate
            if openedStamp != .some(stamp), loadingStamp != .some(stamp) {
                cachedSizeRecord = loadSizeRecord()
                loadClips(file, stamp: stamp)
            } else if openedSet?.isLockedAt(.now) == true, model.menu.state != .locked {
                handleLockExpired()
            }
        } else if openedSet?.isLockedAt(.now) == true, model.menu.state != .locked {
            handleLockExpired()
        }
        applyMenu()
    }

    private func loadClips(_ file: QuickInsertFile?, stamp: Date?) {
        cancelLoad()
        let hadClips = openedSet != nil
        model.isLoadingClips = !hadClips
        if !hadClips {
            model.menu = KeyboardMenu(hasFullAccess: true) { nil }
        }
        loadingStamp = .some(stamp)
        // A reload reads the additions file, so it waits for a write still in flight or the next add overwrites it.
        let pendingWrite = additionsWrite
        loadTask = Task { [weak self] in
            await pendingWrite?.value
            let opened = await Task.detached(priority: .userInitiated) { file.flatMap(Self.open) }.value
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
            let set = opened?.set
            openedStamp = .some(stamp)
            openedSet = set
            additions = opened?.additions ?? KeyboardAdditions()
            setKey = opened?.key
            KeyboardThumbnails.shared.removeAll()
            KeyboardThumbnails.shared.setKey = opened?.key
            showSet()
            model.isLoadingClips = false
            applyMenu()
            capture.start(settings: set?.capture ?? .off)
        }
    }

    private func cancelLoad() {
        loadTask?.cancel()
        loadTask = nil
        loadingStamp = nil
        model.isLoadingClips = false
    }

    private func applyMenu() {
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

    private func handleLockExpired() {
        lockExpiryTask?.cancel()
        lockExpiryTask = nil
        additions = KeyboardAdditions()
        KeyboardThumbnails.shared.removeAll()
        showSet()
        model.closeSearch()
        model.isFillingSnippet = false
        updateHeightIfNeeded()
    }

    private func scheduleLockExpiryIfNeeded(at now: Date) {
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

    private func showSet() {
        let now = Date.now
        if openedSet?.isLockedAt(now) == true {
            additions = KeyboardAdditions()
            KeyboardThumbnails.shared.removeAll()
        }
        let shown = openedSet?.showing(additions.items, at: now)
        model.menu = KeyboardMenu(hasFullAccess: true, now: now) { shown }
        scheduleLockExpiryIfNeeded(at: now)
    }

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

    /// Saved once: the chip goes until the person selects something else.
    private func saveSelection(_ text: String) {
        guard hasFullAccess else { return }
        savedSelection = text
        model.selection = nil
        capture.save(selection: text)
    }

    /// Shown at once and kept in the sealed additions file, so a switch to another keyboard and back still shows it.
    /// Under the History Lock the keyboard saves into the inbox but keeps and shows nothing.
    private func add(_ addition: KeyboardAddition) {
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

    private struct Opened {
        let set: QuickInsertSet?
        let additions: KeyboardAdditions
        let key: SymmetricKey?
    }

    private nonisolated static func open(_ file: QuickInsertFile) -> Opened? {
        do {
            guard let key = try QuickInsertKeyStore.shared().key() else { return Opened(
                set: nil,
                additions: .init(),
                key: nil
            ) }
            let set: QuickInsertSet?
            do {
                set = try file.read(with: key)
            } catch QuickInsertError.missing {
                set = nil
            }
            let pending = Set(SharedInbox.current?.pendingFiles().map(\.lastPathComponent) ?? [])
            let additions: KeyboardAdditions
            do {
                additions = try KeyboardAdditionsFile.current?.read(setKey: key)
                    .current(pendingInboxFiles: pending, setCreatedAt: set?.createdAt) ?? KeyboardAdditions()
            } catch {
                logger.error("The keyboard's additions did not open: \(String(describing: error), privacy: .public)")
                additions = KeyboardAdditions()
            }
            return Opened(set: set, additions: additions, key: key)
        } catch {
            logger.error("The keyboard's set did not open: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}

private extension KeyboardViewController {
    func registerForQuickInsertUpdates() {
        guard !isObservingSetUpdates else { return }
        isObservingSetUpdates = true
        let name = CFNotificationName(AppIdentity.quickInsertDidUpdateNotification as CFString)
        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            observer,
            { _, rawObserver, _, _, _ in
                guard let rawObserver else { return }
                let controller = Unmanaged<KeyboardViewController>.fromOpaque(rawObserver).takeUnretainedValue()
                Task { @MainActor in
                    controller.handleQuickInsertUpdatedNotification()
                }
            },
            name.rawValue,
            nil,
            .deliverImmediately
        )
    }

    func unregisterForQuickInsertUpdates() {
        guard isObservingSetUpdates else { return }
        isObservingSetUpdates = false
        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(), observer, nil, nil)
    }

    func handleQuickInsertUpdatedNotification() {
        guard isAppearing, hasFullAccess else { return }
        openedStamp = nil
        loadingStamp = nil
        model.mediaReloadRevision &+= 1
        refresh(checkSetFile: true)
    }
}
