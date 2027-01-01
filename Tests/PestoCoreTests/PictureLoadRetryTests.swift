// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("A picture load that fails is tried again")
@MainActor
struct PictureLoadRetryTests {
    private let quick: [Duration] = [.milliseconds(1), .milliseconds(1)]

    @Test("a load that works the first time is not repeated")
    func whenFirstLoadWorks_thenItRunsOnce() async {
        var loads = 0
        let value = await PictureLoadRetry.load(delays: quick) { () -> Int? in
            loads += 1
            return 7
        }
        #expect(value == 7)
        #expect(loads == 1)
    }

    @Test("a load that fails twice gives its value on the third try")
    func whenTwoLoadsFail_thenTheThirdCounts() async {
        var loads = 0
        let value = await PictureLoadRetry.load(delays: quick) { () -> Int? in
            loads += 1
            return loads == 3 ? 7 : nil
        }
        #expect(value == 7)
    }

    @Test("a picture that never loads stops after the last try")
    func whenEveryLoadFails_thenItStops() async {
        var loads = 0
        let value = await PictureLoadRetry.load(delays: quick) { () -> Int? in
            loads += 1
            return nil
        }
        #expect(value == nil)
        #expect(loads == 3)
    }

    @Test("a history that locked after the first try is not read again")
    func whenRetryIsRefused_thenNothingMoreLoads() async {
        var loads = 0
        let value = await PictureLoadRetry.load(delays: quick, mayRetry: { false }, attempt: { () -> Int? in
            loads += 1
            return loads == 1 ? nil : 7
        })
        #expect(value == nil)
        #expect(loads == 1)
    }

    @Test("a card that left the screen stops trying")
    func whenCancelledWhileWaiting_thenNothingMoreLoads() async {
        var loads = 0
        let task = Task {
            await PictureLoadRetry.load(delays: [.seconds(60)]) { () -> Int? in
                loads += 1
                return loads == 1 ? nil : 7
            }
        }
        while loads == 0 {
            await Task.yield()
        }
        task.cancel()
        #expect(await task.value == nil)
        #expect(loads == 1)
    }
}
