// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
import os

/// What a running paste stack needs from the system (ADR 0009): a watch for the person's own ⌘V, which pastes the clip
/// Pesto made ready, and the short wait before the next clip is made ready (the app has to read the pasteboard for the
/// paste that just happened first). The stack itself is `AppState.activeStack`.
@MainActor
public final class StackPasteSession {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "StackPasteSession")

    public init() {}

    public private(set) var isWatching = false
    private var monitor: Any?
    private var onUserPaste: (@MainActor () -> Void)?
    private var isNextClipReady = true
    private(set) var preparing: Task<Void, Never>?
    private var pressing: Task<Void, Never>?

    /// Watches for ⌘V in every app. A launch that uses no system integrations (a test) only records that it is
    /// watching, so a test can drive the stack without a real keystroke.
    public func watch(onUserPaste: @escaping @MainActor () -> Void) {
        guard !isWatching else { return }
        isWatching = true
        self.onUserPaste = onUserPaste
        guard LaunchMode.current.usesSystemIntegrations else { return }
        let pasteKey = UInt16(KeyboardLayoutKeyCode.current(for: "v") ?? KeystrokeSynthesizer.ansiKeyCodeForV)
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let isUserPaste = StackKeyPolicy.isUserPaste(
                keyCode: event.keyCode, modifiers: event.modifierFlags, pasteKeyCode: pasteKey,
                isOwnEvent: event.cgEvent.map(KeystrokeSynthesizer.isOwn) ?? false
            )
            guard isUserPaste else { return }
            MainActor.assumeIsolated { self?.userPasted() }
        }
    }

    /// A ⌘V pressed before the next clip is on the pasteboard pastes the one before once more, so the stack stays where
    /// it is: moving on would skip a clip.
    func userPasted() {
        guard isWatching, isNextClipReady else { return }
        onUserPaste?()
    }

    public func prepare(after delay: Duration = .milliseconds(300), _ work: @escaping @MainActor () -> Void) {
        preparing?.cancel()
        isNextClipReady = false
        preparing = Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            work()
            isNextClipReady = true
        }
    }

    /// Presses the stack's advance key in the target app once ⌘ is up (ADR 0009). Nothing is pressed if ⌘ stays down
    /// past the wait or the stack stops first. A test launch records the key to `stack-advance-keys.log` instead of
    /// posting a real keystroke.
    public func pressAfterCommandRelease(
        _ key: StackAdvanceKey,
        commandHeld: @escaping @Sendable () -> Bool = {
            CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand)
        },
        synthesizer: KeystrokeSynthesizer = KeystrokeSynthesizer()
    ) {
        #if DEBUG
        if RuntimeConfiguration.current.mode == .uiTest, key != .none {
            let logURL = AppPaths.supportDirectory.appendingPathComponent("stack-advance-keys.log")
            let line = Data("\(key.rawValue)\n".utf8)
            if let handle = try? FileHandle(forWritingTo: logURL) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: line)
                try? handle.close()
            } else {
                try? line.write(to: logURL)
            }
            return
        }
        #endif
        guard let code = key.keyCode, LaunchMode.current.usesSystemIntegrations else { return }
        pressing?.cancel()
        pressing = Task { @MainActor in
            guard await StackAdvanceKey.waitForCommandRelease(commandHeld: commandHeld),
                  !Task.isCancelled else { return }
            do {
                try synthesizer.synthesizeKey(CGKeyCode(code))
            } catch {
                Self.logger
                    .error("Stack advance key could not be posted: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    public func stop() {
        pressing?.cancel()
        pressing = nil
        preparing?.cancel()
        preparing = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        onUserPaste = nil
        isWatching = false
        isNextClipReady = true
    }
}
#endif
