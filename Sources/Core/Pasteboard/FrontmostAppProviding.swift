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
