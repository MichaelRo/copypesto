// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("Who may make macOS ask about the Keychain")
struct KeychainPermissionTests {
    private typealias Permission = KeychainQuestions.Permission

    @Test("questions stay on after they were allowed during a silent read, in every order")
    func whenAllowedDuringASilentRead_thenTheyStayOn() {
        var permission = Permission(isHeld: true, silent: 1)
        permission.isHeld = false
        #expect(!permission.processMayAsk)
        permission.silent -= 1
        #expect(permission.processMayAsk)

        permission = Permission(isHeld: true, silent: 2, asking: 1)
        #expect(permission.processMayAsk)
        permission.asking -= 1
        #expect(!permission.processMayAsk)
    }

    @Test("while a question is up nobody else touches the keychain unless questions are allowed for all")
    func whenSomeoneAsks_thenOthersStayAway() {
        let held = Permission(isHeld: true, asking: 1)
        #expect(held.mayTouch(.asking, isUnlocked: false))
        #expect(!held.mayTouch(.inherited, isUnlocked: true))
        #expect(!held.mayTouch(.silent, isUnlocked: true))
        #expect(!Permission(asking: 1).mayTouch(.silent, isUnlocked: true))
        #expect(Permission(asking: 1).mayTouch(.inherited, isUnlocked: true))
    }

    @Test("a silent or held call leaves a locked keychain alone")
    func whenLocked_thenOnlyAnAllowedCallTouchesIt() {
        for isHeld in [false, true] {
            let permission = Permission(isHeld: isHeld)
            #expect(!permission.mayTouch(.silent, isUnlocked: false))
            #expect(permission.mayTouch(.silent, isUnlocked: true))
            #expect(permission.mayTouch(.silent, isUnlocked: nil))
            #expect(permission.mayTouch(.inherited, isUnlocked: false) == !isHeld)
        }
    }
}
