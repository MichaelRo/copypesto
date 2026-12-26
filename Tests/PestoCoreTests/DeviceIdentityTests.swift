// SPDX-License-Identifier: MIT
import Foundation
import Security
import Testing
@testable import PestoCore

@Suite("DeviceIdentity")
struct DeviceIdentityTests {
    /// Runs `body` with an identity in its own Keychain namespace and deletes whatever it stored, so a test run leaves
    /// nothing in the login Keychain.
    private func withIdentity<T>(_ body: (DeviceIdentity) throws -> T) rethrows -> T {
        let tag = UUID().uuidString
        let identity = DeviceIdentity(
            service: "io.pesto.app.tests.\(tag)",
            account: "io.pesto.app.tests.deviceID.\(tag)"
        )
        defer { Self.delete(identity) }
        return try body(identity)
    }

    private static func delete(_ identity: DeviceIdentity) {
        SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: identity.service,
            kSecAttrAccount as String: identity.account
        ] as CFDictionary)
    }

    private static func exists(_ identity: DeviceIdentity) -> Bool {
        SecItemCopyMatching([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: identity.service,
            kSecAttrAccount as String: identity.account
        ] as CFDictionary, nil) == errSecSuccess
    }

    @Test("a test's identity is removed from the Keychain when it is done")
    func whenTheTestEnds_thenNothingIsLeftInTheKeychain() throws {
        var used: DeviceIdentity?
        try withIdentity { identity in
            _ = try identity.loadOrCreate()
            #expect(Self.exists(identity))
            used = identity
        }
        #expect(try !Self.exists(#require(used)))
    }

    @Test("whenCalledTwice_thenReturnsSameID")
    func whenCalledTwice_thenReturnsSameID() throws {
        try withIdentity { identity in
            let first = try identity.loadOrCreate()
            let second = try identity.loadOrCreate()
            #expect(first == second)
        }
    }

    @Test("whenIDExists_thenReturnsValidUUID")
    func whenIDExists_thenReturnsValidUUID() throws {
        try withIdentity { identity in
            let id = try identity.loadOrCreate()
            #expect(UUID(uuidString: id) != nil)
        }
    }

    @Test("whenIDExists_thenIsRFC4122Format")
    func whenIDExists_thenIsRFC4122Format() throws {
        try withIdentity { identity in
            let id = try identity.loadOrCreate()
            // UUID strings are 36 chars: 8-4-4-4-12 hex digits separated by hyphens,
            // uppercased by UUID.uuidString.
            let pattern = #"^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$"#
            #expect(id.range(of: pattern, options: .regularExpression) != nil)
        }
    }

    @Test("an unreadable item in the way is an error, not an identity that was never stored")
    func whenAnUnreadableItemBlocksTheWrite_thenThrows() {
        withIdentity { identity in
            let blocker: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: identity.service,
                kSecAttrAccount as String: identity.account,
                kSecValueData as String: Data([0xFF, 0xFE, 0xFD])
            ]
            #expect(SecItemAdd(blocker as CFDictionary, nil) == errSecSuccess)

            #expect(throws: BlobEncryption.Error.self) { try identity.loadOrCreate() }
        }
    }

    @Test("under a test launch the identity is the session's and the login Keychain is never read")
    func whenNotTheApp_thenTheSessionsIdentityAndNoKeychain() {
        let configuration = RuntimeConfiguration(mode: .uiTest, session: "abc", seed: .empty, accessibility: .trusted)
        let untouched = DeviceIdentity(service: "io.pesto.app.tests.\(UUID())", account: "never-created")

        #expect(DeviceIdentity.current(configuration: configuration, identity: untouched) == "uitest-device-abc")
        #expect(!Self.exists(untouched), "a test launch must not create a Keychain item")
    }

    private static let appLaunch = RuntimeConfiguration(
        mode: .normal,
        session: "app",
        seed: .empty,
        accessibility: .trusted
    )

    @Test("a new install keeps its identity in the preferences and never writes to the Keychain")
    func whenANewInstallStarts_thenTheIdentityIsInThePreferencesOnly() {
        let defaults = ThrowawayDefaults.make()
        let untouched = DeviceIdentity(service: "io.pesto.app.tests.\(UUID())", account: "never-created")

        let first = DeviceIdentity.current(configuration: Self.appLaunch, identity: untouched, defaults: defaults)

        #expect(first != "unknown" && !first.isEmpty)
        #expect(!Self.exists(untouched), "a new install must not create a Keychain item")
        #expect(DeviceIdentity.current(configuration: Self.appLaunch, identity: untouched, defaults: defaults) == first)
    }

    @Test("an older install brings its Keychain identity into the preferences once, then never reads the Keychain")
    func whenAnOlderInstallStarts_thenItsIdentityIsKeptAndTheKeychainIsReadOnce() throws {
        let defaults = ThrowawayDefaults.make()
        try withIdentity { identity in
            let old = try identity.loadOrCreate()

            #expect(DeviceIdentity
                .current(configuration: Self.appLaunch, identity: identity, defaults: defaults) == old)
            Self.delete(identity)

            #expect(DeviceIdentity
                .current(configuration: Self.appLaunch, identity: identity, defaults: defaults) == old)
            #expect(!Self.exists(identity))
        }
    }

    private static let closed: Result<String?, any Error> =
        .failure(BlobEncryption.Error.keychainAccessFailed(errSecInteractionNotAllowed))

    @Test("an id that only a password would open is passed over, unless sync or backup knows this Mac by it")
    func whenTheOldIDIsClosed_thenOnlySyncAndBackupWaitForIt() {
        #expect(DeviceIdentity.settled(Self.closed, isUnlocked: true, isNeeded: false) != nil)
        #expect(DeviceIdentity.settled(Self.closed, isUnlocked: true, isNeeded: true) == nil)
    }

    @Test("a locked keychain or another error is not a reason to become a new device")
    func whenTheKeychainIsLockedOrFails_thenNoNewID() {
        let failed: Result<String?, any Error> = .failure(BlobEncryption.Error.keychainAccessFailed(errSecIO))
        #expect(DeviceIdentity.settled(Self.closed, isUnlocked: false, isNeeded: false) == nil)
        #expect(DeviceIdentity.settled(Self.closed, isUnlocked: nil, isNeeded: false) == nil)
        #expect(DeviceIdentity.settled(failed, isUnlocked: true, isNeeded: false) == nil)
        #expect(DeviceIdentity.settled(.success("old"), isUnlocked: true, isNeeded: true) == "old")
    }

    @Test("an id read with the person's yes is kept, and another key is not taken for one")
    func whenTheIDWasAllowed_thenItIsKept() {
        let defaults = ThrowawayDefaults.make()

        #expect(!DeviceIdentity.keep(account: "other", data: Data("key".utf8), defaults: defaults))
        #expect((defaults.value(for: Setting.deviceID) as String).isEmpty)
        #expect(DeviceIdentity.keep(
            account: AppIdentity.deviceIDAccount, data: Data("old".utf8), defaults: defaults
        ))
        #expect((defaults.value(for: Setting.deviceID) as String) == "old")
    }

    @Test("two parts of Pesto asking at once on a new install get the same id")
    func whenAskedAtOnce_thenOneID() async {
        nonisolated(unsafe) let defaults = ThrowawayDefaults.make()
        let ids = await withTaskGroup(of: String.self) { group in
            for _ in 0..<32 {
                group.addTask {
                    DeviceIdentity.current(configuration: Self.appLaunch, defaults: defaults, legacyLoader: { nil })
                }
            }
            return await group.reduce(into: Set<String>()) { $0.insert($1) }
        }
        #expect(ids.count == 1)
    }
}
