// SPDX-License-Identifier: MIT
import Foundation

/// A change refused because the History Lock is on and the history is locked (ADR 0003).
public struct HistoryLockedError: LocalizedError, Equatable {
    public init() {}

    public var errorDescription: String? {
        String(localized: "Your history is locked. Unlock it, then try again.")
    }
}
