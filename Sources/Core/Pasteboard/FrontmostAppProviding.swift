// SPDX-License-Identifier: MIT
import Foundation

/// Minimal workspace protocol — `NSWorkspace.frontmostApplication` access.
/// `frontmostBundleID()` is async because `NSWorkspace` is main-actor-isolated
/// in Swift 6 strict mode. The watcher (an actor) awaits this on each tick.
public protocol FrontmostAppProviding: Sendable {
    func frontmostBundleID() async -> String?
    /// Apps that were frontmost within the last `interval` seconds. The poll can run after the user has
    /// already switched away from the app that made the copy.
    func recentBundleIDs(within interval: TimeInterval) async -> [String]
    func recentBundleIDs(within interval: TimeInterval, currentChangeCount: Int?) async -> [String]
}

public extension FrontmostAppProviding {
    func recentBundleIDs(within _: TimeInterval) async -> [String] {
        []
    }

    func recentBundleIDs(within interval: TimeInterval, currentChangeCount _: Int?) async -> [String] {
        await recentBundleIDs(within: interval)
    }
}

#if os(macOS)
import AppKit

public final class SystemFrontmostAppProvider: FrontmostAppProviding {
    private let history = FrontmostHistory()
    /// Notification token written once in `init` and removed only in `deinit` after all references are gone.
    private nonisolated(unsafe) var observer: (any NSObjectProtocol)?

    public convenience init() {
        self.init(pasteboard: AppPasteboard.reader)
    }

    public init(pasteboard: any PasteboardReading) {
        history.record(NSWorkspace.shared.frontmostApplication?.bundleIdentifier, changeCount: pasteboard.changeCount)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: nil
        ) { [history] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            history.record(app?.bundleIdentifier, changeCount: pasteboard.changeCount)
        }
    }

    deinit {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    }

    public func frontmostBundleID() async -> String? {
        await MainActor.run {
            Self.sourceBundleID(frontmost: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        }
    }

    /// The film's seed names the app a live copy came from: in a UI-test run the frontmost app is whatever the
    /// developer has open (Terminal, Claude), which would be printed on the shelf's card. The runner writes the app
    /// into `copy-source` in the shared work directory before each copy (Safari when it has not).
    nonisolated static func sourceBundleID(
        frontmost: String?,
        configuration: RuntimeConfiguration = .current,
        workDirectory: URL = AppPaths.supportDirectory
    )
    -> String? {
        guard configuration.mode == .uiTest, configuration.seed == .lunchRush else { return frontmost }
        let named = (try? String(contentsOf: workDirectory.appendingPathComponent("copy-source"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return named?.isEmpty == false ? named : "com.apple.Safari"
    }

    public func recentBundleIDs(within interval: TimeInterval) async -> [String] {
        history.bundleIDs(within: interval)
    }

    public func recentBundleIDs(within interval: TimeInterval, currentChangeCount: Int?) async -> [String] {
        history.bundleIDs(within: interval, currentChangeCount: currentChangeCount)
    }
}
#endif
