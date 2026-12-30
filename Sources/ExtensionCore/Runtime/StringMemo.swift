// SPDX-License-Identifier: MIT
import Synchronization

/// Two-generation bounded memoization table for pure view/card helpers.
///
/// Rotating `current` into `previous` when `current` reaches `generationCapacity` avoids full-cache cold-miss cliffs
/// during scrolling while strictly bounding peak RAM (at most `2 * generationCapacity` entries, ideal for memory-tight
/// iOS Keyboard and Widget extensions). `clear()` releases all backing storage (`keepingCapacity: false`).
final class BoundedMemo<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    private struct Generations {
        var current: [Key: Value] = [:]
        var previous: [Key: Value] = [:]
    }

    private let generationCapacity: Int
    private let state = Mutex<Generations>(Generations())

    init(capacity: Int = 512) {
        generationCapacity = max(1, capacity / 2)
    }

    func value(for key: Key, compute: () -> Value) -> Value {
        let cached: Value? = state.withLock { gens in
            if let hit = gens.current[key] { return hit }
            if let hit = gens.previous[key] {
                if gens.current.count >= generationCapacity {
                    gens.previous = gens.current
                    gens.current = [:]
                }
                gens.current[key] = hit
                return hit
            }
            return nil
        }
        if let cached { return cached }
        let found = compute()
        state.withLock { gens in
            if gens.current.count >= generationCapacity {
                gens.previous = gens.current
                gens.current = [:]
            }
            gens.current[key] = found
        }
        return found
    }

    func clear() {
        state.withLock { gens in
            gens.current.removeAll(keepingCapacity: false)
            gens.previous.removeAll(keepingCapacity: false)
        }
    }
}

typealias StringMemo<Value: Sendable> = BoundedMemo<String, Value>
