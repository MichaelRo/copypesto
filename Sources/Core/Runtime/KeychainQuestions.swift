// SPDX-License-Identifier: MIT
import Foundation
import Security

/// Whether macOS may put its Keychain dialogs up for this process. The login keychain asks whenever a read needs the
/// person, from any thread and before Pesto shows anything, so it is held from launch until the history's key is
/// settled: a read that would have asked fails at once. `kSecUseAuthenticationUIFail` does not do this, the dialog
/// comes all the same (tried on macOS 15.7 and 26.6). iOS has no such dialog.
public enum KeychainQuestions {
    public static func hold() {
        setAllowed(false)
    }

    public static func allow() {
        setAllowed(true)
    }

    static func silently<T>(_ body: () throws -> T) rethrows -> T {
        try with(allowed: false, body)
    }

    /// For one read the person has just said yes to.
    static func asking<T>(_ body: () throws -> T) rethrows -> T {
        try with(allowed: true, body)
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

    static var mayTouch: Bool {
        isAllowed || isUnlocked != false
    }

    private static func with<T>(allowed: Bool, _ body: () throws -> T) rethrows -> T {
        let before = isAllowed
        setAllowed(allowed)
        defer { setAllowed(before) }
        return try body()
    }

    #if os(macOS)
    private static let keychain: any LoginKeychain = SystemLoginKeychain()

    private static var isAllowed: Bool {
        keychain.interactionAllowed()
    }

    private static func setAllowed(_ allowed: Bool) {
        keychain.setInteractionAllowed(allowed)
    }

    /// nil when there is no login keychain to ask about.
    static var isUnlocked: Bool? {
        keychain.isUnlocked()
    }

    static func unlock() -> OSStatus {
        keychain.unlock()
    }
    #else
    private static let isAllowed = true
    static let isUnlocked: Bool? = nil

    private static func setAllowed(_: Bool) {}

    static func unlock() -> OSStatus {
        errSecSuccess
    }
    #endif
}

#if os(macOS)
/// The calls are deprecated with the file-based keychain and have no replacement for it (TN3137). Behind a protocol
/// they compile without a warning.
private protocol LoginKeychain: Sendable {
    func interactionAllowed() -> Bool
    func setInteractionAllowed(_ allowed: Bool)
    func isUnlocked() -> Bool?
    func unlock() -> OSStatus
}

private struct SystemLoginKeychain: LoginKeychain {
    @available(macOS, deprecated: 10.10)
    func interactionAllowed() -> Bool {
        var allowed = DarwinBoolean(true)
        SecKeychainGetUserInteractionAllowed(&allowed)
        return allowed.boolValue
    }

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

    /// macOS asks for the keychain's password itself; Pesto never sees it.
    @available(macOS, deprecated: 10.10)
    func unlock() -> OSStatus {
        SecKeychainUnlock(nil, 0, nil, false)
    }
}
#endif
