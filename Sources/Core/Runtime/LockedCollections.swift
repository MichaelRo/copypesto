// SPDX-License-Identifier: MIT
import Foundation

/// The collections locked on this device (ADR 0003), as `Setting.lockedCollections` stores them.
public enum LockedCollections {
    public static func ids(from stored: String) -> Set<UUID> {
        Set(stored.split(separator: ",").compactMap {
            UUID(uuidString: $0.trimmingCharacters(in: .whitespacesAndNewlines))
        })
    }

    public static func encode(_ ids: Set<UUID>) -> String {
        ids.map(\.uuidString).sorted().joined(separator: ",")
    }

    public static func toggle(_ id: UUID, in stored: String) -> String {
        var current = ids(from: stored)
        if current.remove(id) == nil { current.insert(id) }
        return encode(current)
    }

    public static func lock(_ id: UUID, in store: UserDefaults = AppDefaults.store) {
        store.set(encode(current(from: store).union([id])), for: Setting.lockedCollections)
    }

    public static func current(from store: UserDefaults = AppDefaults.store) -> Set<UUID> {
        ids(from: store.value(for: Setting.lockedCollections))
    }
}

/// The collection locks an importer may read and add to. It never takes one away.
public struct CollectionLocks: Sendable {
    let current: @Sendable () -> Set<UUID>
    let lock: @Sendable (UUID) -> Void

    public init(current: @escaping @Sendable () -> Set<UUID>, lock: @escaping @Sendable (UUID) -> Void) {
        self.current = current
        self.lock = lock
    }

    public static let thisDevice = CollectionLocks(
        current: { LockedCollections.current() }, lock: { LockedCollections.lock($0) }
    )
}
