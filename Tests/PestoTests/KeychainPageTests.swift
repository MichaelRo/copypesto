// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import Security
import Synchronization
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("The page before macOS asks for the password")
    @MainActor
    struct KeychainPageTests {
        private func page(_ access: HistoryKeyAccess, _ mac: Mac, _ settled: Settled) -> KeychainPageController {
            let page = KeychainPageController(access: access, asker: mac.asker) { settled.times += 1 }
            _ = page.show()
            return page
        }

        @Test("looking asks nothing; the button asks once, off the main thread, and launch goes on")
        func whenAlwaysAllow_thenLaunchGoesOn() async {
            let mac = Mac(.needsApproval, answer: .always)
            let settled = Settled()
            let page = page(.needsApproval, mac, settled)

            await page.look()
            await page.look()
            #expect(mac.asked == 0)
            await page.goOn()

            #expect(mac.asked == 1)
            #expect(!mac.askedOnMain)
            #expect(settled.times == 1)
            #expect(page.window == nil)
        }

        @Test("the page has room for every stage")
        func whenShown_thenItHasASize() throws {
            let page = page(.needsApproval, Mac(.needsApproval, answer: .always), Settled())
            let size = try #require(page.window?.frame.size)
            page.window?.close()

            #expect(size.width == KeychainPage.width)
            #expect(size.height > 260 && size.height < 520)
        }

        @Test("the page stands below the middle, clear of macOS's dialog, and never under the Dock")
        func whenPlaced_thenLowerButOnScreen() {
            let screen = CGRect(x: 0, y: 80, width: 1024, height: 660)
            let roomy = CGRect(x: 250, y: 240, width: 520, height: 370)
            #expect(KeychainPage.origin(centered: roomy, on: screen) == CGPoint(x: 250, y: 180))
            let tight = CGRect(x: 250, y: 120, width: 520, height: 620)
            #expect(KeychainPage.origin(centered: tight, on: screen) == CGPoint(x: 250, y: 92))
        }

        @Test("a no asks nothing more by itself, and says the clips are still there")
        func whenDenied_thenItWaitsForAnotherPress() async {
            let mac = Mac(.needsApproval, answer: .refused)
            let settled = Settled()
            let page = page(.needsApproval, mac, settled)

            await page.goOn()
            await page.look()
            await page.look()

            #expect(mac.asked == 1)
            #expect(settled.times == 0)
            #expect(page.approval.stage == .refused)
            #expect(KeychainPageWords(stage: .refused).lines.joined().contains("Nothing was deleted"))
            page.window?.close()
        }

        @Test("Allow without Always says macOS will ask again, then goes on")
        func whenAllowedOnce_thenItSaysSo() async {
            let mac = Mac(.needsApproval, answer: .once)
            let settled = Settled()
            let page = page(.needsApproval, mac, settled)

            await page.goOn()
            #expect(page.approval.stage == .openForNow)
            #expect(settled.times == 0)
            await page.goOn()

            #expect(settled.times == 1)
            #expect(mac.asked == 1)
        }

        @Test("a locked keychain is unlocked first, and the key is a press of its own")
        func whenLocked_thenUnlockedFirst() async {
            let mac = Mac(.locked, answer: .always)
            let settled = Settled()
            let page = page(.locked, mac, settled)

            await page.goOn()
            #expect(mac.unlocks == 1)
            #expect(mac.asked == 0)
            #expect(page.approval.stage == .oneMoreStep)
            await page.goOn()

            #expect(settled.times == 1)
        }

        @Test("a keychain unlocked from somewhere else lets launch go on by itself, once")
        func whenOpenedElsewhere_thenLaunchGoesOn() async {
            let mac = Mac(.locked, answer: .always)
            let settled = Settled()
            let page = page(.locked, mac, settled)

            mac.set(.ready)
            await page.look()
            await page.look()

            #expect(settled.times == 1)
            #expect(mac.asked == 0)
        }

        @Test("in the welcome the card settles with no window of its own")
        func whenShownInTheWelcome_thenItSettles() async {
            let mac = Mac(.locked, answer: .always)
            let settled = Settled()
            let step = KeychainPageController(access: .locked, asker: mac.asker) { settled.times += 1 }
            step.watch()

            await step.goOn()
            await step.goOn()

            #expect(settled.times == 1)
            #expect(step.window == nil)
        }

        @Test("a welcome that was closed leaves nothing behind that acts when the keychain is unlocked later")
        func whenTheWelcomeCloses_thenItsStepIsOver() async {
            let mac = Mac(.locked, answer: .always)
            let settled = Settled()
            var step: KeychainPageController? = KeychainPageController(access: .locked, asker: mac.asker) {
                settled.times += 1
            }
            weak let gone = step
            step?.watch()
            step?.stop()
            mac.set(.ready)
            await step?.look()
            #expect(settled.times == 0)

            step = nil
            #expect(gone == nil)
        }

        @Test("before a button makes macOS ask, the words name the feature and how often it will ask")
        func whenAFeatureAsks_thenItSaysHowOften() throws {
            for feature in KeychainRequestWords.Feature.allCases {
                #expect(KeychainRequestWords(.nothing, for: feature) == nil)
                let once = try #require(KeychainRequestWords(.approval(times: 1), for: feature))
                let twice = try #require(KeychainRequestWords(.approval(times: 2), for: feature))
                #expect(!once.text.contains("macOS asks for each"))
                #expect(twice.text.contains("There are 2 keys, and macOS asks for each."))
            }
        }

        @Test("the welcome does not talk of clips a new person never had", arguments: [
            KeyApproval.Stage.locked, .stillLocked, .unreachable
        ])
        func whenInTheWelcome_thenNoClipsAreClaimed(stage: KeyApproval.Stage) {
            let words = KeychainPageWords(stage: stage, inWelcome: true).lines.joined()
            #expect(!words.contains("deleted"))
            #expect(!words.contains("still here"))
            #expect(words.contains("Pesto encrypts your clips"))
        }

        @Test("every stage has a title, and only the two where macOS has the question have no button")
        func everyStageSpeaks() {
            for stage in KeyApproval.Stage.allCases {
                let words = KeychainPageWords(stage: stage)
                #expect(!words.title.isEmpty)
                #expect(words.button.isEmpty == (stage == .asking || stage == .unlocking))
            }
        }
    }
}

private struct MacState {
    var access: HistoryKeyAccess
    var asked = 0
    var unlocks = 0
    var askedOnMain = false
}

private final class Mac: Sendable {
    private let state: Mutex<MacState>
    let answer: KeyApproval.Answer

    init(_ access: HistoryKeyAccess, answer: KeyApproval.Answer) {
        state = Mutex(MacState(access: access))
        self.answer = answer
    }

    var asked: Int {
        state.withLock { $0.asked }
    }

    var unlocks: Int {
        state.withLock { $0.unlocks }
    }

    var askedOnMain: Bool {
        state.withLock { $0.askedOnMain }
    }

    func set(_ access: HistoryKeyAccess) {
        state.withLock { $0.access = access }
    }

    var asker: KeychainPageController.Asker {
        .init(
            access: { self.state.withLock { $0.access } },
            unlock: { self.state.withLock { $0.unlocks += 1
                $0.access = .needsApproval
            } },
            ask: { self.state.withLock {
                $0.asked += 1
                $0.askedOnMain = Thread.isMainThread
                if self.answer != .refused { $0.access = .ready }
                return self.answer
            } }
        )
    }
}

private final class Settled {
    var times = 0
}
