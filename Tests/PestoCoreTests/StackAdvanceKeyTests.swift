// SPDX-License-Identifier: MIT
import Synchronization
import Testing
@testable import PestoCore

@Suite("Stack advance key")
struct StackAdvanceKeyTests {
    @Test("a key is pressed only when one is chosen, events can be posted, and clips are left")
    func whenDeciding_thenOnlyBetweenClips() {
        #expect(StackAdvanceKey.tab.shouldPress(isLastItem: false, canPostEvents: true))
        #expect(StackAdvanceKey.return.shouldPress(isLastItem: false, canPostEvents: true))
        #expect(!StackAdvanceKey.none.shouldPress(isLastItem: false, canPostEvents: true))
        #expect(!StackAdvanceKey.return.shouldPress(isLastItem: true, canPostEvents: true))
        #expect(!StackAdvanceKey.tab.shouldPress(isLastItem: false, canPostEvents: false))
    }

    @Test("Tab and Return have their key codes, and none has none")
    func whenKeyCodes_thenANSI() {
        #expect(StackAdvanceKey.tab.keyCode == 0x30)
        #expect(StackAdvanceKey.return.keyCode == 0x24)
        #expect(StackAdvanceKey.none.keyCode == nil)
        #expect(StackAdvanceKey(rawValue: "garbage") == nil)
    }

    @Test("the stored default is Nothing")
    func whenNeverChosen_thenNothing() {
        #expect(StackAdvanceKey(rawValue: Setting.stackAdvanceKey.defaultValue) == StackAdvanceKey.none)
    }

    @Test("the wait ends once ⌘ is let go, not before")
    func whenCommandReleased_thenWaitEnds() async {
        let checks = Mutex(0)
        let released = await StackAdvanceKey.waitForCommandRelease(
            commandHeld: { checks.withLock { $0 += 1
                return $0 < 4
            } },
            poll: .milliseconds(1), timeout: .seconds(2)
        )
        #expect(released)
        #expect(checks.withLock { $0 } == 4)
    }

    @Test("⌘ held past the timeout gives up, so nothing is pressed as ⌘Tab")
    func whenCommandNeverReleased_thenGivesUp() async {
        let released = await StackAdvanceKey.waitForCommandRelease(
            commandHeld: { true }, poll: .milliseconds(1), timeout: .milliseconds(30)
        )
        #expect(!released)
    }

    @Test("a cancelled wait does not press")
    func whenCancelled_thenGivesUp() async {
        let task = Task {
            await StackAdvanceKey.waitForCommandRelease(
                commandHeld: { true }, poll: .milliseconds(5), timeout: .seconds(5)
            )
        }
        task.cancel()
        #expect(await task.value == false)
    }
}
