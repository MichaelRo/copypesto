// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// Shows the Keychain page and asks macOS when the person says so. What it asks is handed in, so a test drives it with
/// no Keychain.
@MainActor
@Observable
final class KeychainPageController {
    struct Asker {
        var access: @Sendable () -> HistoryKeyAccess
        var unlock: @Sendable () -> Void
        var ask: @Sendable () -> KeyApproval.Answer
        var questions: @Sendable () -> Int

        init(
            access: @escaping @Sendable () -> HistoryKeyAccess, unlock: @escaping @Sendable () -> Void,
            ask: @escaping @Sendable () -> KeyApproval.Answer,
            questions: @escaping @Sendable () -> Int = { 1 }
        ) {
            self.access = access
            self.unlock = unlock
            self.ask = ask
            self.questions = questions
        }

        init(_ keychain: HistoryKeychain) {
            self.init(
                access: { keychain.access() }, unlock: { keychain.unlock() }, ask: { keychain.ask() },
                questions: { keychain.questionCount() }
            )
        }
    }

    private(set) var approval: KeyApproval
    private(set) var questions: Int
    @ObservationIgnored private(set) var window: NSWindow?
    @ObservationIgnored private let asker: Asker
    @ObservationIgnored private let settled: () -> Void
    @ObservationIgnored private var watching: Task<Void, Never>?

    init(access: HistoryKeyAccess, asker: Asker, settled: @escaping () -> Void) {
        approval = KeyApproval(access)
        questions = asker.questions()
        self.asker = asker
        self.settled = settled
    }

    func show() -> NSWindow {
        let host = SafeHostingView(pesto: KeychainPageRoot(controller: self))
        host.safeAreaRegions = []
        host.setAccessibilityLabel(String(localized: "Pesto and your Keychain"))
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: KeychainPage.size),
            styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = String(localized: "Pesto and your Keychain")
        window.isMovableByWindowBackground = true
        // Not the hosting view itself: as the content view it takes room for the title bar on macOS 26 all the same.
        let container = NSView(frame: CGRect(origin: .zero, size: window.frame.size))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        window.contentView = container
        window.center()
        self.window = window
        watch()
        return window
    }

    /// Without a window of its own: the welcome shows the card.
    func watch() {
        watching = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.look()
            }
        }
    }

    /// The page's main button.
    func goOn() async {
        if approval.stage == .openForNow {
            approval.goOn()
            return finishIfDone()
        }
        let asker = asker
        switch approval.next(asker.access()) {
        case .unlock:
            await Task.detached(priority: .userInitiated) { asker.unlock() }.value
            approval.unlockEnded(asker.access())
            questions = asker.questions()
        case .key:
            Announcer.announce(KeychainPageWords(stage: .asking).title, priority: .high)
            await approval.answered(Task.detached(priority: .userInitiated) { asker.ask() }.value)
        case nil:
            break
        }
        window?.makeKeyAndOrderFront(nil)
        finishIfDone()
    }

    func look() {
        switch approval.stage {
        case .asking, .unlocking, .openForNow, .done: return
        case .willAsk, .locked, .stillLocked, .unreachable, .refused: break
        }
        let before = approval.stage
        approval.observe(asker.access())
        if approval.stage != before { questions = asker.questions() }
        finishIfDone()
    }

    private func finishIfDone() {
        guard approval.stage == .done, watching != nil else { return }
        watching?.cancel()
        watching = nil
        window?.close()
        window = nil
        settled()
    }
}

private struct KeychainPageRoot: View {
    let controller: KeychainPageController

    var body: some View {
        KeychainPage(
            stage: controller.approval.stage, questions: controller.questions,
            goOn: { Task { await controller.goOn() } }, quit: { NSApp.terminate(nil) }
        )
    }
}
