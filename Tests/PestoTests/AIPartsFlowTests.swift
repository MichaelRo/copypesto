// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import Testing
@testable import Pesto

private final class ModelLog: @unchecked Sendable {
    private let lock = NSLock()
    private var messages: [String] = []

    var all: [String] {
        lock.withLock { messages }
    }

    func add(_ message: String) {
        lock.withLock { messages.append(message) }
    }
}

private final class RunOrderGate: @unchecked Sendable {
    private let lock = NSLock()
    private var enteredFirst: CheckedContinuation<Void, Never>?
    private var releaseFirst: CheckedContinuation<Void, Never>?
    private var releaseSecond: CheckedContinuation<Void, Never>?
    private var firstDidEnter = false
    private var firstDidRelease = false
    private var secondDidRelease = false
    private var calls = 0

    func nextCall() -> Int {
        lock.withLock {
            calls += 1
            return calls
        }
    }

    func enterFirstAndWait() async {
        let waiting = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            firstDidEnter = true
            let c = enteredFirst
            enteredFirst = nil
            return c
        }
        waiting?.resume()
        await withCheckedContinuation { cont in
            let already = lock.withLock { () -> Bool in
                if firstDidRelease { return true }
                releaseFirst = cont
                return false
            }
            if already { cont.resume() }
        }
    }

    func waitForFirstEntered() async {
        await withCheckedContinuation { cont in
            let already = lock.withLock { () -> Bool in
                if firstDidEnter { return true }
                enteredFirst = cont
                return false
            }
            if already { cont.resume() }
        }
    }

    func finishFirst() {
        let waiting = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            firstDidRelease = true
            let c = releaseFirst
            releaseFirst = nil
            return c
        }
        waiting?.resume()
    }

    func waitForSecond() async {
        await withCheckedContinuation { cont in
            let already = lock.withLock { () -> Bool in
                if secondDidRelease { return true }
                releaseSecond = cont
                return false
            }
            if already { cont.resume() }
        }
    }

    func finishSecond() {
        let waiting = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            secondDidRelease = true
            let c = releaseSecond
            releaseSecond = nil
            return c
        }
        waiting?.resume()
    }
}

@Suite("A long summary read a part at a time")
@MainActor
struct AIPartsFlowTests {
    private let long = (0..<60).map { "sentence number \($0)." }.joined(separator: " ")

    private func state(
        log: ModelLog = ModelLog(), failOn call: Int? = nil, hangOn hang: Int? = nil
    )
    -> AppState {
        let state = AppState()
        state.aiCoordinator = AIActionCoordinator(
            availability: { .available },
            complete: { _, message in
                log.add(message)
                let number = log.all.count
                if number == call { throw URLError(.cannotConnectToHost) }
                if number == hang { try await Task.sleep(for: .seconds(30)) }
                return "summary \(number)"
            },
            budget: { 100 }
        )
        return state
    }

    private func settle(_ state: AppState) async {
        for _ in 0..<200 {
            let reading = state.aiResult?.progress.map { $0.isReading || $0.isCombining } ?? false
            if !state.aiIsLoading, !reading { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test("the first part is read at once and the rest wait for the person")
    func whenLongSummary_thenFirstPartOnly() async throws {
        let log = ModelLog()
        let state = state(log: log)

        state.runAIAction(.summarize, text: long)
        await settle(state)

        let progress = try #require(state.aiResult?.progress)
        #expect(progress.answers.count == 1 && progress.next?.index == 2)
        #expect(log.all.count == 1, "no part was read ahead of the click")
        #expect(state.aiRun != nil)
    }

    @Test("each click reads one more part, the last offers Combine, and Combine is one more call")
    func whenReadingOn_thenOneCallEach() async throws {
        let log = ModelLog()
        let state = state(log: log)
        state.runAIAction(.summarize, text: long)
        await settle(state)
        let parts = try #require(state.aiResult?.progress?.partCount)

        for read in 2...parts {
            state.readNextAIPart()
            await settle(state)
            #expect(log.all.count == read)
        }
        let done = try #require(state.aiResult?.progress)
        #expect(done.next == nil && !done.hasCombined)
        #expect(state.aiResult?.result.contains("summary 1") == true && state.aiResult?.result
            .contains("summary \(parts)") == true)

        state.combineAIParts()
        await settle(state)

        #expect(log.all.count == parts + 1)
        #expect(state.aiResult?.progress?.hasCombined == true)
        #expect(state.aiResult?.result == "summary \(parts + 1)")
    }

    @Test("a part that fails keeps the ones before it, and Try Again asks for the same part")
    func whenAPartFails_thenEarlierOnesStay() async throws {
        let state = state(failOn: 2)
        state.runAIAction(.summarize, text: long)
        await settle(state)

        state.readNextAIPart()
        await settle(state)

        var progress = try #require(state.aiResult?.progress)
        #expect(progress.answers.count == 1 && progress.failure != nil && progress.next?.index == 2)

        state.readNextAIPart()
        await settle(state)

        progress = try #require(state.aiResult?.progress)
        #expect(progress.answers.count == 2 && progress.failure == nil)
    }

    @Test("Cancel keeps the parts already read and ignores the call it ended")
    func whenCancelled_thenPartsKept() async throws {
        let state = state(hangOn: 2)
        state.runAIAction(.summarize, text: long)
        await settle(state)

        state.readNextAIPart()
        #expect(state.aiResult?.progress?.isReading == true)
        state.cancelAIPart()
        await settle(state)

        let progress = try #require(state.aiResult?.progress)
        #expect(!progress.isReading && progress.answers.count == 1 && progress.failure == nil)
    }

    @Test("closing the panel, or locking the history, drops the rest of the text")
    func whenCleared_thenRunDropped() async {
        let state = state()
        state.runAIAction(.summarize, text: long)
        await settle(state)
        #expect(state.aiRun != nil)

        state.aiResult = nil

        #expect(state.aiRun == nil)
    }

    @Test("a rewrite, a short text and the start of a bigger clip are one request, as before")
    func whenNotChunked_thenSingleResult() async {
        for run in [
            { (state: AppState) in state.runAIAction(.toneConcise, text: self.long) },
            { (state: AppState) in state.runAIAction(.summarize, text: "short") },
            { (state: AppState) in state.runAIAction(.summarize, text: self.long, totalCharacters: 9000) }
        ] {
            let state = state()
            run(state)
            await settle(state)
            #expect(state.aiResult?.progress == nil)
            #expect(state.aiRun == nil)
        }
    }

    @Test("starting a second AI run cancels the first without clearing loading or closing the panel")
    func whenSecondRunReplacesSuspendedFirstRun_thenCancelledFirstRunDoesNotClosePanel() async throws {
        let gate = RunOrderGate()
        let state = AppState()
        state.aiCoordinator = AIActionCoordinator(
            availability: { .available },
            complete: { _, _ in
                let call = gate.nextCall()
                if call == 1 {
                    await gate.enterFirstAndWait()
                    return "stale first"
                }
                await gate.waitForSecond()
                return "fresh second"
            },
            budget: { 100 }
        )

        state.runAIAction(.toneConcise, text: "first clip")
        await gate.waitForFirstEntered()
        #expect(state.aiIsLoading)
        #expect(state.isAIResultOpen)

        // Start a second run while the first is suspended, then let the cancelled first run finish.
        state.runAIAction(.toneConcise, text: "second clip")
        gate.finishFirst()
        try await Task.sleep(for: .milliseconds(50))

        // First run must NOT clear loading or close the panel belonging to the second run.
        #expect(state.aiIsLoading)
        #expect(state.isAIResultOpen)
        #expect(state.aiResult == nil)

        gate.finishSecond()
        await settle(state)

        #expect(!state.aiIsLoading)
        #expect(state.isAIResultOpen)
        #expect(state.aiResult?.result == "fresh second")
    }

    @Test("cancelling an in-flight AI run directly clears loading and closes the panel")
    func whenCancelAIWorkCalledDirectly_thenLoadingClears() async throws {
        let gate = RunOrderGate()
        let state = AppState()
        state.aiCoordinator = AIActionCoordinator(
            availability: { .available },
            complete: { _, _ in
                await gate.enterFirstAndWait()
                return "never shown"
            },
            budget: { 100 }
        )

        state.runAIAction(.toneConcise, text: "cancel me")
        await gate.waitForFirstEntered()
        #expect(state.aiIsLoading)
        #expect(state.isAIResultOpen)

        state.cancelAIWork()
        #expect(!state.aiIsLoading)
        #expect(!state.isAIResultOpen)

        gate.finishFirst()
        try await Task.sleep(for: .milliseconds(50))
        #expect(state.aiResult == nil)
        #expect(!state.aiIsLoading)
    }

    @Test("cancelling a second AI action while an earlier answer is still showing clears isAIResultOpen")
    func whenSecondAIActionIsCancelledWhileEarlierAnswerExists_thenShelfDoesNotStayStuckOpen() async throws {
        let gate = RunOrderGate()
        let state = AppState()
        state.aiCoordinator = AIActionCoordinator(
            availability: { .available },
            complete: { _, text in
                if text.contains("second") {
                    await gate.enterFirstAndWait()
                    return "never shown"
                }
                return "first answer"
            },
            budget: { 100 }
        )

        state.runAIAction(.toneConcise, text: "first clip")
        await settle(state)
        #expect(state.aiResult?.result == "first answer")
        #expect(state.isAIResultOpen)

        state.runAIAction(.toneConcise, text: "second clip")
        await gate.waitForFirstEntered()
        #expect(state.aiIsLoading)
        #expect(state.isAIResultOpen)

        state.cancelAIWork()
        #expect(!state.aiIsLoading)
        #expect(state.aiResult == nil)
        #expect(!state.isAIResultOpen)

        gate.finishFirst()
        try await Task.sleep(for: .milliseconds(50))
        #expect(state.aiResult == nil)
        #expect(!state.isAIResultOpen)
    }
}
