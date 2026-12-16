// SPDX-License-Identifier: MIT
import Foundation

/// What the review needs to know about the device right now. Every default is the settled state, so a test or a
/// caller names only what differs.
public struct SetupFacts: Equatable, Sendable {
    public struct Count: Equatable, Sendable {
        public var total: Int
        public var days: Int

        public init(total: Int, days: Int) {
            self.total = total
            self.days = days
        }
    }

    public var accessibilityTrusted = true
    public var pasteAccessNeedsAttention = false
    public var launchesAtLogin = true
    public var checksForUpdates = true
    public var linkPreviews = true
    public var keepsRemoteCopies = true
    public var addsCopiesOnOpen = false
    public var addCopiesBlocked = false
    public var keyboardIsSetUp = false
    public var backupIsSetUp = true
    public var backupProblem = false
    public var pinnedAndSnippets = 0
    public var linksCopied = Count(total: 0, days: 0)
    /// The history is locked or its contents are covered: the review then shows no evidence at all.
    public var contentIsHidden = false

    public init() {}

    public static let settled = SetupFacts()
}
