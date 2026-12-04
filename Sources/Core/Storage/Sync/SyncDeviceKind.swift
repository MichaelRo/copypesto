// SPDX-License-Identifier: MIT
import Foundation

/// What kind of device is speaking, so a sync sentence names it ("this Mac", "this iPhone"). Every kind calls the
/// others "your other devices", because any of them can sync with any other.
public enum SyncDeviceKind: String, Sendable, CaseIterable {
    case mac
    case iPhone
    case iPad

    public var name: String {
        switch self {
        case .mac: "Mac"
        case .iPhone: "iPhone"
        case .iPad: "iPad"
        }
    }

    public var thisDevice: String {
        "this \(name)"
    }
}
