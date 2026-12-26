// SPDX-License-Identifier: MIT
import Foundation
import Security
import Synchronization

/// Whether macOS may put its Keychain dialogs up for this process. The login keychain asks whenever a read needs the
/// person, from any thread and at any time, so it never may by itself: a read that would have asked fails at once, and
/// only one the person has just said yes to in Pesto asks. `kSecUseAuthenticationUIFail` does not do this, the dialog
/// comes all the same (tried on macOS 15.7 and 26.6). iOS has no such dialog.
public enum KeychainQuestions {
    /// The process has one switch, so the questions that are up are counted here and the switch follows.
    private static let questions = Mutex(0)
    private static let startsSilent: Void = setProcessMayAsk(false)
    @TaskLocal static var isAsking = false

    /// For a read the person has just said yes to.
    static func asking<T>(_ body: () throws -> T) rethrows -> T {
        change(by: 1)
        defer { change(by: -1) }
        return try $isAsking.withValue(true, operation: body)
    }

    /// Every call on the login keychain goes through these. A locked keychain is not touched at all without a
    /// question, not even to look up a name or delete an item that is not there: macOS takes the failed try as the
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

    private static var mayTouch: Bool {
        _ = startsSilent
        return mayTouch(isAsking: isAsking, questions: questions.withLock { $0 }, isUnlocked: { isUnlocked })
    }

    /// While someone else's question is up the switch is on for everyone, so a caller that may not ask stays away. The
    /// lock state comes last: the Keychain may not answer until that question is closed.
    static func mayTouch(isAsking: Bool, questions: Int, isUnlocked: () -> Bool?) -> Bool {
        isAsking || questions == 0 && isUnlocked() != false
    }

    private static func change(by step: Int) {
        _ = startsSilent
        questions.withLock { count in
            count += step
            setProcessMayAsk(count > 0)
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

    static func unlock() {}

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
