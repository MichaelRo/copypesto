// SPDX-License-Identifier: MIT
import Foundation
import Synchronization
import Testing
@testable import PestoCore

@Suite("The sealed, per-device file of learned sensitivity rules (ADR 0090)")
struct LearnedRuleStoreTests {
    private struct KeychainLocked: Error {}

    private func fileURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("learned-rules-\(UUID().uuidString)")
            .appendingPathComponent("learned-sensitivity.sealed")
    }

    private func cover(_ host: String) -> LearnedRuleChange {
        LearnedRuleChange(
            added: [LearnedSensitivityRule(kind: .coverHost, key: host, learnedAt: .now, sourceAppName: "Safari")],
            removed: []
        )
    }

    @Test("what a choice taught reads back in a new process, and the file holds no host in the clear")
    func whenAChoiceIsLearned_thenItReadsBackSealed() throws {
        let url = fileURL()
        let store = LearnedRuleStore(fileURL: url, isEnabled: { true })
        #expect(store.apply(cover("private-intranet.example")))
        store.waitForWrites()

        let reopened = LearnedRuleStore(fileURL: url, isEnabled: { true })
        #expect(reopened.all().contains(.coverHost, "private-intranet.example"))
        let onDisk = try Data(contentsOf: url)
        #expect(onDisk.range(of: Data("private-intranet".utf8)) == nil)
        #expect(onDisk.range(of: Data("Safari".utf8)) == nil)
    }

    @Test("choices made at once from many threads are all kept, in memory and on disk")
    func whenChoicesArriveConcurrently_thenNoneIsLost() async {
        let url = fileURL()
        let store = LearnedRuleStore(fileURL: url, isEnabled: { true })

        await withTaskGroup(of: Void.self) { group in
            for index in 0..<40 {
                group.addTask {
                    store.apply(self.cover("site-\(index).example"))
                    _ = store.all()
                }
            }
        }
        store.waitForWrites()

        #expect(store.all().all.count == 40)
        #expect(LearnedRuleStore(fileURL: url, isEnabled: { true }).all().all.count == 40)
    }

    @Test("when the key cannot be read the file is kept, the rules read as none, and nothing is written over it")
    func whenTheKeyIsUnavailable_thenTheFileIsKeptAndNotOverwritten() throws {
        let url = fileURL()
        let first = LearnedRuleStore(fileURL: url, isEnabled: { true })
        first.apply(cover("kept.example"))
        first.waitForWrites()
        let bytes = try Data(contentsOf: url)

        let locked = LearnedRuleStore(fileURL: url, isEnabled: { true }, keyProbe: { throw KeychainLocked() })
        #expect(locked.applied().isEmpty)
        #expect(!locked.apply(cover("other.example")))
        locked.waitForWrites()
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test("a failed key read is retried after a while, not on every copy")
    func whenTheKeyComesBack_thenTheRulesReadAfterTheRetryInterval() {
        let url = fileURL()
        let first = LearnedRuleStore(fileURL: url, isEnabled: { true })
        first.apply(cover("back.example"))
        first.waitForWrites()
        let probes = Mutex(0)
        let now = Mutex(Date(timeIntervalSince1970: 0))
        let store = LearnedRuleStore(
            fileURL: url, isEnabled: { true },
            keyProbe: {
                let count = probes.withLock { $0 += 1
                    return $0
                }
                if count == 1 { throw KeychainLocked() }
            },
            clock: { now.withLock { $0 } }
        )
        #expect(store.all().isEmpty)
        #expect(store.all().isEmpty)
        #expect(probes.withLock { $0 } == 1)
        now.withLock { $0 = $0.addingTimeInterval(LearnedRuleStore.retryInterval + 1) }
        #expect(store.all().contains(.coverHost, "back.example"))
    }

    @Test("with learning off a copy is judged without the rules, which Settings still lists")
    func whenLearningIsOff_thenRulesAreListedButNotApplied() {
        let enabled = Mutex(true)
        let store = LearnedRuleStore(fileURL: fileURL(), isEnabled: { enabled.withLock { $0 } })
        store.apply(cover("example.com"))
        enabled.withLock { $0 = false }
        #expect(store.applied().isEmpty)
        #expect(!store.learns)
        #expect(store.all().contains(.coverHost, "example.com"))
    }

    @Test("Forget All empties the rules and removes the file")
    func whenReset_thenNothingIsLeft() {
        let url = fileURL()
        let store = LearnedRuleStore(fileURL: url, isEnabled: { true })
        store.apply(cover("example.com"))
        store.reset()
        store.waitForWrites()
        #expect(store.all().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("Forget removes one rule and keeps the rest")
    func whenOneRuleIsForgotten_thenTheOthersStay() {
        let store = LearnedRuleStore(fileURL: fileURL(), isEnabled: { true })
        store.apply(cover("a.example"))
        store.apply(cover("b.example"))
        store.forget(ids: ["coverHost:a.example"])
        #expect(store.all().all.map(\.key) == ["b.example"])
    }
}
