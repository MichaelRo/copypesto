// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Synchronization

/// Lightweight per-container synchronization gate preventing SwiftData `@Attribute(.externalStorage)` blob faults
/// from racing with destructive commits (`deleteItems`, `clearNonPinned`, `pruneHistory`, `pruneTimedExpirations`).
///
/// Readers (Phase-A DTO projections in `ThumbnailService`, `QuickInsertSelection`, `WidgetSnapshotSelection`,
/// `ClipContent`) acquire `withReadLock` ONLY while fetching rows and eagerly copying blob bytes into contiguous
/// `Data` — never across an `await` and never waiting on `@MainActor`. Writers (`StorageService` deletes) acquire
/// `withWriteLock` ONLY around their synchronous delete + `saveOrRollback()` commit and bump `generation`.
public enum StoreMutationGate {
    private final class ContainerGate: Sendable {
        private let state = Mutex<UInt64>(0)

        var generation: UInt64 {
            state.withLock { $0 }
        }

        func read<T>(_ body: () throws -> T) rethrows -> T {
            try state.withLock { _ in
                try body()
            }
        }

        func write<T>(_ body: () throws -> T) rethrows -> T {
            try state.withLock { generation in
                defer { generation &+= 1 }
                return try body()
            }
        }
    }

    private struct WeakGateBox {
        weak var container: ModelContainer?
        let gate: ContainerGate
    }

    private static let gates = Mutex<[ObjectIdentifier: WeakGateBox]>([:])

    private static func gate(for container: ModelContainer) -> ContainerGate {
        let key = ObjectIdentifier(container)
        return gates.withLock { map in
            if let existing = map[key], existing.container === container {
                return existing.gate
            }
            if map.count > 16 {
                map = map.filter { $0.value.container != nil }
            }
            let created = ContainerGate()
            map[key] = WeakGateBox(container: container, gate: created)
            return created
        }
    }

    /// Monotonic counter incremented on every destructive commit for `container`. Snapshot writers check this before
    /// publishing Phase-B output so a stale pre-delete snapshot is never written over a deletion.
    public static func generation(for container: ModelContainer) -> UInt64 {
        gate(for: container).generation
    }

    /// Acquires the container gate for synchronous Phase-A SwiftData fetches & eager blob copies.
    /// Never perform network, crypto, imaging, disk writes, or `await` inside `body`.
    public static func withReadLock<T>(for container: ModelContainer, _ body: () throws -> T) rethrows -> T {
        try gate(for: container).read(body)
    }

    /// Acquires the container gate around synchronous destructive SwiftData commits and advances `generation`.
    public static func withWriteLock<T>(for container: ModelContainer, _ body: () throws -> T) rethrows -> T {
        try gate(for: container).write(body)
    }

    /// Materializes a `_PFExternalReferenceData` or lazy slice into a standalone contiguous `Data` buffer so releasing
    /// the gate (and any later delete of the external storage file) cannot invalidate the bytes.
    @inline(__always)
    public static func copyDetached(_ data: Data) -> Data {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress, !raw.isEmpty else { return Data() }
            return Data(bytes: base, count: raw.count)
        }
    }
}
