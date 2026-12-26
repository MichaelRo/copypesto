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
                guard let self, !Task.isCancelled else { return }
                await look()
            }
        }
    }

    /// The welcome was closed: nothing it had in mind may happen later by itself.
    func stop() {
        watching?.cancel()
        watching = nil
    }

    /// The page's main button.
    func goOn() async {
        if approval.stage == .openForNow {
            approval.goOn()
            return finishIfDone()
        }
        let asker = asker
        switch await approval.next(Self.offMain(asker.access)) {
        case .unlock:
            await Self.offMain(asker.unlock)
            await approval.unlockEnded(Self.offMain(asker.access))
            questions = await Self.offMain(asker.questions)
        case .key:
            await approval.answered(Self.offMain(asker.ask))
        case nil:
            break
        }
        window?.makeKeyAndOrderFront(nil)
        finishIfDone()
    }

    func look() async {
        switch approval.stage {
        case .asking, .unlocking, .openForNow, .done: return
        case .willAsk, .locked, .stillLocked, .unreachable, .refused: break
        }
        let before = approval.stage
        await approval.observe(Self.offMain(asker.access))
        if approval.stage != before { questions = await Self.offMain(asker.questions) }
        finishIfDone()
    }

    /// The Keychain answers through another process, and while it has a question up it does not answer at all.
    private static func offMain<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await Task.detached(priority: .userInitiated, operation: work).value
    }

    private func finishIfDone() {
        guard approval.stage == .done, watching != nil else { return }
        stop()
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
