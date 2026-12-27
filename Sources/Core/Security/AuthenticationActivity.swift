// SPDX-License-Identifier: MIT
import Synchronization

/// Whether Pesto itself is asking for Face ID, Touch ID or the passcode. The system's sheet makes the app inactive, as
/// leaving it does, and the iPhone's cover must tell the two apart (ADR 0020).
public final class AuthenticationActivity: Sendable {
    public static let shared = AuthenticationActivity()

    private let running = Mutex(0)

    init() {}

    public var isAsking: Bool {
        running.withLock { $0 > 0 }
    }

    func during<Value: Sendable>(_ ask: @Sendable () async -> Value) async -> Value {
        running.withLock { $0 += 1 }
        defer { running.withLock { $0 -= 1 } }
        return await ask()
    }
}
