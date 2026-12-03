// SPDX-License-Identifier: MIT
import os
import PestoCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Pesto's optional keyboard (ADRs 0061-0063). It types numbers and punctuation into the app, and with Full Access
/// inserts the clips of the sealed quick-insert set that AutoFill reads too; its search page's letters type only into
/// its own field. It never opens the store, the history key or the inbox's private key and makes no network request.
/// Only `KeyboardClipboardCapture` reads the general pasteboard, and only what the person chose to save (ADR 0104).
final class KeyboardViewController: UIInputViewController {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "Keyboard")

    private let model = KeyboardModel()
    private var heightConstraint: NSLayoutConstraint?
    private let capture = KeyboardClipboardCapture()
    private var openedSet: QuickInsertSet?
    private var noticeTask: Task<Void, Never>?
    private var isAppearing = false
    private var loadingStamp: Date??
    private var loadTask: Task<Void, Never>?
    /// The file's modification date when the set was last opened: the outer optional says whether it was opened at
    /// all since the keyboard appeared.
    private var openedStamp: Date??

    override func viewDidLoad() {
        super.viewDidLoad()
        let keys = KeyboardKeys(
            insert: { [weak self] text in self?.textDocumentProxy.insertText(text) },
            deleteBackward: { [weak self] in self?.textDocumentProxy.deleteBackward() },
            switchKeyboard: { [weak self] in self?.advanceToNextInputMode() },
            contextBefore: { [weak self] in self?.textDocumentProxy.documentContextBeforeInput },
            contextAfter: { [weak self] in self?.textDocumentProxy.documentContextAfterInput },
            relayout: { [weak self] in
                guard let self else { return }
                self.updateHeightIfNeeded()
            },
            setKeyboardSize: { [weak self] size in
                guard let self else { return }
                model.keyboardSize = size
                updateHeightIfNeeded()
                guard hasFullAccess else { return }
                do {
                    try KeyboardSizeStore.current?.save(size)
                } catch {
                    Self.logger.error("Saving keyboard size failed: \(error.localizedDescription, privacy: .public)")
                }
            },
            // Opening Pesto needs Full Access on iOS 26 (ADR 0072); without it the keyboard says where the settings
            // are.
            openURL: hasFullAccess ? { [weak self] url in
                guard let self else { return }
                HostURLOpener.open(url, from: self)
            } : nil,
            selectedText: { [weak self] in self?.textDocumentProxy.selectedText },
            adjustCaret: { [weak self] in self?.textDocumentProxy.adjustTextPosition(byCharacterOffset: $0) },
            documentID: { [weak self] in self?.textDocumentProxy.documentIdentifier ?? UUID() }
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
        inputView?.allowsSelfSizing = true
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
        model.isLoadingClips = hasFullAccess && openedStamp == nil
        followHostAppearance()
        refresh()
        updateHeightIfNeeded()
    }

    private func followHostAppearance() {
        let style = KeyboardAppearanceStyle.style(for: textDocumentProxy.keyboardAppearance)
        if view.overrideUserInterfaceStyle != style { view.overrideUserInterfaceStyle = style }
        let effective = style == .unspecified ? view.traitCollection.userInterfaceStyle : style
        let isDark: Bool? = switch effective {
        case .dark: true
        case .light: false
        default: nil
        }
        if model.appearanceIsDark != isDark { model.appearanceIsDark = isDark }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isAppearing = false
        cancelLoad()
        capture.stop()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // A keyboard process can stay warm in the background: keep no opened clips in it.
        model.menu = KeyboardMenu(hasFullAccess: false) { nil }
        model.keyboardSize = .medium
        model.word = nil
        model.dismissedWord = nil
        model.closeSearch()
        model.forgetInsert()
        KeyboardThumbnails.shared.removeAll()
        openedStamp = nil
        openedSet = nil
        model.savedCopies = []
        noticeTask?.cancel()
        model.captureNotice = nil
    }

    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        followHostAppearance()
        refresh()
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        followHostAppearance()
        refresh()
    }

    private var currentHeight: CGFloat {
        KeyboardLayout.totalHeight(
            size: model.keyboardSize,
            isRegular: traitCollection.horizontalSizeClass == .regular,
            isLandscape: traitCollection.verticalSizeClass == .compact,
            isSearching: model.showsExpandedPage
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
    private func refresh() {
        guard isAppearing else { return }
        let needsSwitch = needsInputModeSwitchKey
        if model.showsGlobeKey != needsSwitch { model.showsGlobeKey = needsSwitch }
        defer {
            // Full Access taken away or the set emptied while searching: the page has nothing left to search.
            if model.isSearching, model.menu.state != .ready {
                model.closeSearch()
                updateHeightIfNeeded()
            }
        }
        guard hasFullAccess else {
            cancelLoad()
            capture.stop()
            model.menu = KeyboardMenu(hasFullAccess: false) { nil }
            model.keyboardSize = .medium
            model.adopt(query: nil, contextBefore: nil)
            KeyboardThumbnails.shared.removeAll()
            openedStamp = nil
            updateHeightIfNeeded()
            return
        }
        let file = QuickInsertFile.current
        let stamp = file?.modificationDate
        if openedStamp != .some(stamp), loadingStamp != .some(stamp) {
            loadClips(file, stamp: stamp)
        }
        applyMenu()
    }

    private func loadClips(_ file: QuickInsertFile?, stamp: Date?) {
        cancelLoad()
        model.isLoadingClips = true
        model.menu = KeyboardMenu(hasFullAccess: true) { nil }
        KeyboardThumbnails.shared.removeAll()
        loadingStamp = .some(stamp)
        loadTask = Task { [weak self] in
            let set = await Task.detached(priority: .userInitiated) { file.flatMap(Self.open) }.value
            guard !Task.isCancelled, let self else { return }
            loadingStamp = nil
            loadTask = nil
            guard isAppearing, hasFullAccess else {
                model.isLoadingClips = false
                return
            }
            openedStamp = .some(stamp)
            openedSet = set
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
        let resolvedSize: KeyboardSize = if let record = KeyboardSizeStore.current?.load(),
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
        // Selected text (or the last word before the caret) searches the clips; nothing of it is kept (ADR 0062).
        let before = textDocumentProxy.documentContextBeforeInput
        let query = model.menu.state == .ready
            ? KeyboardWord.query(
                selected: textDocumentProxy.selectedText,
                before: before,
                after: textDocumentProxy.documentContextAfterInput
            )
            : nil
        model.adopt(query: query, contextBefore: before)
    }

    private func setUpCapture() {
        pasteConfiguration = UIPasteConfiguration(acceptableTypeIdentifiers: [
            UTType.plainText.identifier, UTType.utf8PlainText.identifier, UTType.url.identifier,
            UTType.image.identifier
        ])
        capture.offers = { [weak self] waiting in
            guard let self, model.copyWaiting != waiting else { return }
            model.copyWaiting = waiting
        }
        capture.finished = { [weak self] outcome in self?.captureFinished(outcome) }
    }

    private func showSet() {
        let shown = openedSet?.showing(model.savedCopies)
        model.menu = KeyboardMenu(hasFullAccess: true) { shown }
    }

    /// Apple's Paste button was tapped: iOS hands over the copy without asking.
    override func paste(itemProviders: [NSItemProvider]) {
        capture.save(tapped: itemProviders)
    }

    private func captureFinished(_ outcome: KeyboardClipboardCapture.Outcome) {
        let notice: KeyboardCaptureNotice
        switch outcome {
        case let .saved(copy):
            notice = .saved
            if let copy, isAppearing, openedSet != nil {
                model.savedCopies.append(copy)
                showSet()
                applyMenu()
            }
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

    private nonisolated static func open(_ file: QuickInsertFile) -> QuickInsertSet? {
        do {
            return try file.openSet(keys: .shared())
        } catch {
            logger.error("The keyboard's set did not open: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}
