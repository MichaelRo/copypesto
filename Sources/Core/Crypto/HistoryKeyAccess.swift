// SPDX-License-Identifier: MIT
import Foundation
import Security

/// What stands between Pesto and the key to its history, found out without macOS asking anything.
public enum HistoryKeyAccess: Equatable, Sendable {
    case ready
    case absent
    /// The key was made by a Pesto with another signature, so macOS wants the person's password before it hands it
    /// over.
    case needsApproval
    /// The login keychain is locked, so no key can be read or stored.
    case locked
    case unavailable(OSStatus)

    static func judge(
        presence: KeyPresence, silentRead: () -> OSStatus, isUnlocked: () -> Bool?
    )
    -> HistoryKeyAccess {
        switch presence {
        case let .unavailable(status):
            return .unavailable(status)
        case .absent:
            return isUnlocked() == false ? .locked : .absent
        case .present:
            if isUnlocked() == false { return .locked }
            let status = silentRead()
            return switch status {
            case errSecSuccess: .ready
            case errSecItemNotFound: .absent
            case errSecAuthFailed, errSecInteractionNotAllowed, errSecInteractionRequired:
                .needsApproval
            default: .unavailable(status)
            }
        }
    }
}
