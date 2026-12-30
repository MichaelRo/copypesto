// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

/// Weak-reference registry keyed by opaque integer tokens for Darwin notification observers (K3).
/// Prevents use-after-free if a Darwin notification arrives while a `KeyboardViewController`'s `isolated deinit`
/// is still queued on `@MainActor`.
enum KeyboardDarwinRegistry {
    // Thread-safety: only mutated/read inside `state`'s `Mutex`; the referenced `KeyboardViewController`
    // is `@MainActor`-isolated so callers only touch it after hopping to `@MainActor`.
    private final class WeakBox: @unchecked Sendable {
        weak var controller: KeyboardViewController?

        init(_ controller: KeyboardViewController) {
            self.controller = controller
        }
    }

    private struct State {
        var nextToken: UInt64 = 1
        var boxes: [UInt64: WeakBox] = [:]
    }

    private static let state = Mutex(State())

    static func register(_ controller: KeyboardViewController) -> UInt64 {
        state.withLock { current in
            let token = current.nextToken
            current.nextToken &+= 1
            if current.nextToken == 0 { current.nextToken = 1 }
            current.boxes[token] = WeakBox(controller)
            return token
        }
    }

    static func unregister(_ token: UInt64) {
        state.withLock { _ = $0.boxes.removeValue(forKey: token) }
    }

    static func controller(for token: UInt64) -> KeyboardViewController? {
        state.withLock { $0.boxes[token]?.controller }
    }
}
