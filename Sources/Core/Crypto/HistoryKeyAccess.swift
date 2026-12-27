// SPDX-License-Identifier: MIT
import Foundation

/// What stands between Pesto and the key to its history, found out without macOS asking anything.
public enum HistoryKeyAccess: Equatable, Sendable {
    case ready
    case absent
    /// Keys are stored, every one was read, and none of them opens the history.
    case opensNothing
    /// The key was made by a Pesto with another signature, so macOS wants the person's password before it hands it
    /// over.
    case needsApproval
    /// The login keychain is locked, so no key can be read or stored.
    case locked
    case unavailable(OSStatus)
}
