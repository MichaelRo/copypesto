// SPDX-License-Identifier: MIT
import Foundation
import Security
import Synchronization

/// Whether macOS may put its Keychain dialogs up for this process. The login keychain asks whenever a read needs the
/// person, from any thread and before Pesto shows anything, so it is held from launch until the history's key is
/// settled: a read that would have asked fails at once. `kSecUseAuthenticationUIFail` does not do this, the dialog
/// comes all the same (tried on macOS 15.7 and 26.6). iOS has no such dialog.
public enum KeychainQuestions {
    enum Mode {
        case inherited, silent, asking
    }

    /// The process has one switch, so what each caller may do is counted here and the switch follows.
    struct Permission: Equatable {
        var isHeld = false
        var silent = 0
        var asking = 0

        var processMayAsk: Bool {
            asking > 0 || !isHeld && silent == 0
        }

        /// While someone else's question is up the switch is on for everyone, so a caller that may not ask stays away.
        func mayTouch(_ mode: Mode, isUnlocked: Bool?) -> Bool {
            switch mode {
            case .asking: true
            case .inherited where !isHeld: true
            case .inherited, .silent: asking == 0 && isUnlocked != false
            }
        }
    }

    private static let permission = Mutex(Permission())
    @TaskLocal private static var mode = Mode.inherited

    public static func hold() {
        change { $0.isHeld = true }
    }

    public static func allow() {
        change { $0.isHeld = false }
    }

    static func silently<T>(_ body: () throws -> T) rethrows -> T {
        change { $0.silent += 1 }
        defer { change { $0.silent -= 1 } }
        return try $mode.withValue(.silent, operation: body)
    }

    /// For one read the person has just said yes to.
    static func asking<T>(_ body: () throws -> T) rethrows -> T {
        change { $0.asking += 1 }
        defer { change { $0.asking -= 1 } }
        return try $mode.withValue(.asking, operation: body)
    }

    /// Every call on the login keychain goes through these. While questions are held a locked keychain is not touched
    /// at all, not even to look up a name or delete an item that is not there: macOS takes the failed try as the
    /// person's no, and then never shows its unlock dialog to this process again (tried on macOS 15.7 and 26.6).
    public static func copyMatching(_ query: [String: Any], _ item: inout CFTypeRef?) -> OSStatus {
        guard mayTouch else { return errSecInteractionNotAllowed }
        return SecItemCopyMatching(query as CFDictionary, &item)
    }

    /// Whether an item is there, without reading what it holds.
    public static func find(_ query: [String: Any]) -> OSStatus {
        guard mayTouch else { return errSecInteractionNotAllowed }
        return SecItemCopyMatching(query as CFDictionary, nil)
    }

    public static func add(_ attributes: [String: Any]) -> OSStatus {
        guard mayTouch else { return errSecInteractionNotAllowed }
        return SecItemAdd(attributes as CFDictionary, nil)
    }

    public static func update(_ query: [String: Any], _ changes: [String: Any]) -> OSStatus {
        guard mayTouch else { return errSecInteractionNotAllowed }
        return SecItemUpdate(query as CFDictionary, changes as CFDictionary)
    }

    @discardableResult
    public static func delete(_ query: [String: Any]) -> OSStatus {
        guard mayTouch else { return errSecInteractionNotAllowed }
        return SecItemDelete(query as CFDictionary)
    }

    /// The item is there, and macOS wants the person before it hands it over.
    static func needsPerson(_ status: OSStatus) -> Bool {
        [errSecAuthFailed, errSecInteractionNotAllowed, errSecInteractionRequired].contains(status)
    }

    static var isAsking: Bool {
        mode == .asking
    }

    static var mayTouch: Bool {
        permission.withLock { $0 }.mayTouch(mode, isUnlocked: isUnlocked)
    }

    private static func change(_ change: (inout Permission) -> Void) {
        permission.withLock { permission in
            change(&permission)
            setProcessMayAsk(permission.processMayAsk)
        }
    }

    #if os(macOS)
    private static let keychain: any LoginKeychain = SystemLoginKeychain()

    private static func setProcessMayAsk(_ allowed: Bool) {
        keychain.setInteractionAllowed(allowed)
    }

    /// nil when there is no login keychain to ask about.
    static var isUnlocked: Bool? {
        keychain.isUnlocked()
    }

    /// macOS asks for the keychain's own password; Pesto never sees it.
    static func unlock() {
        asking { _ = keychain.unlock() }
    }
    #else
    static let isUnlocked: Bool? = nil

    private static func setProcessMayAsk(_: Bool) {}
    #endif
}

#if os(macOS)
/// The calls are deprecated with the file-based keychain and have no replacement for it (TN3137). Behind a protocol
/// they compile without a warning.
private protocol LoginKeychain: Sendable {
    func setInteractionAllowed(_ allowed: Bool)
    func isUnlocked() -> Bool?
    func unlock() -> OSStatus
}

private struct SystemLoginKeychain: LoginKeychain {
    @available(macOS, deprecated: 10.10)
    func setInteractionAllowed(_ allowed: Bool) {
        SecKeychainSetUserInteractionAllowed(allowed)
    }

    @available(macOS, deprecated: 10.10)
    func isUnlocked() -> Bool? {
        var status: SecKeychainStatus = 0
        guard SecKeychainGetStatus(nil, &status) == errSecSuccess else { return nil }
        return status & kSecUnlockStateStatus != 0
    }

    @available(macOS, deprecated: 10.10)
    func unlock() -> OSStatus {
        SecKeychainUnlock(nil, 0, nil, false)
    }
}
#endif
