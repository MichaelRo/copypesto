// SPDX-License-Identifier: MIT
import Foundation
import os
@testable import PestoCore

/// The locks of a device that is not this one, so a test never writes the shared setting.
final class FakeLocks: Sendable {
    private let ids: OSAllocatedUnfairLock<Set<UUID>>

    init(_ ids: Set<UUID> = []) {
        self.ids = OSAllocatedUnfairLock(initialState: ids)
    }

    var locked: Set<UUID> {
        ids.withLock { $0 }
    }

    var locks: CollectionLocks {
        CollectionLocks(current: { self.locked }, lock: { id in self.ids.withLock { _ = $0.insert(id) } })
    }
}
