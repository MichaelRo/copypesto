// SPDX-License-Identifier: MIT
import Testing
@testable import PestoMobile

@Suite("Keyboard and AutoFill status")
@MainActor
struct QuickInsertStatusTests {
    private final class Answers {
        var autoFill: [Bool]
        var keyboard: [Bool]

        init(autoFill: [Bool], keyboard: [Bool]) {
            self.autoFill = autoFill
            self.keyboard = keyboard
        }

        func next(_ list: ReferenceWritableKeyPath<Answers, [Bool]>) -> Bool {
            self[keyPath: list].count > 1 ? self[keyPath: list].removeFirst() : self[keyPath: list][0]
        }
    }

    private func status(autoFill: [Bool], keyboard: [Bool]) -> QuickInsertStatus {
        let answers = Answers(autoFill: autoFill, keyboard: keyboard)
        return QuickInsertStatus(
            reader: .init(
                isAutoFillOn: { answers.next(\.autoFill) }, isKeyboardAdded: { answers.next(\.keyboard) }
            ),
            pauses: [.zero, .zero, .zero]
        )
    }

    @Test("a late yes from iOS after the trip to Settings is shown")
    func whenIOSAnswersLate_thenTheStatusFollows() async {
        let status = status(autoFill: [false, false, true], keyboard: [false, true])

        await status.follow()

        #expect(status.isAutoFillOn)
        #expect(status.isKeyboardAdded)
        #expect(status.isAnyOn)
    }

    @Test("turning it off in Settings is shown too")
    func whenTurnedOff_thenTheStatusFollows() async {
        let status = status(autoFill: [true, false], keyboard: [true, false])
        await status.refresh()
        #expect(status.isAutoFillOn)

        await status.follow()

        #expect(!status.isAutoFillOn)
        #expect(!status.isKeyboardAdded)
        #expect(!status.isAnyOn)
    }

    @Test("a yes to iOS's question is shown at once, and the last reading has the final word")
    func whenGranted_thenOnUntilIOSDisagrees() async {
        let agrees = status(autoFill: [true], keyboard: [false])
        await agrees.turnedOnAutoFill()
        #expect(agrees.isAutoFillOn)

        let disagrees = status(autoFill: [false], keyboard: [false])
        await disagrees.turnedOnAutoFill()
        #expect(!disagrees.isAutoFillOn)
    }

    @Test("a question iOS never answers does not hold up the screen, and changes nothing")
    func whenIOSNeverAnswers_thenTheKeyboardIsStillRead() async {
        let status = QuickInsertStatus(
            reader: .init(
                isAutoFillOn: { await withUnsafeContinuation { (_: UnsafeContinuation<Bool, Never>) in } },
                isKeyboardAdded: { true }
            ),
            pauses: [], patience: .milliseconds(50)
        )

        await status.refresh()

        #expect(!status.isAutoFillOn)
        #expect(status.isKeyboardAdded)
    }

    @Test("a no from iOS right after the person's yes does not flicker on a screen that reads meanwhile")
    func whenAnotherScreenReadsDuringTheGrant_thenItStaysOn() async {
        let answers = Answers(autoFill: [false], keyboard: [false])
        let status = QuickInsertStatus(
            reader: .init(isAutoFillOn: { answers.next(\.autoFill) }, isKeyboardAdded: { false }),
            pauses: [.milliseconds(200)]
        )
        let grant = Task { await status.turnedOnAutoFill() }
        while !status.isAutoFillOn {
            await Task.yield()
        }

        await status.refresh()
        #expect(status.isAutoFillOn)

        answers.autoFill = [true]
        await grant.value
        #expect(status.isAutoFillOn)
    }

    @Test("a change made beside Pesto in Split View is seen while the screen stays open")
    func whenItChangesLater_thenTheWatchSeesIt() async {
        let answers = Answers(autoFill: [false], keyboard: [false])
        let status = QuickInsertStatus(
            reader: .init(
                isAutoFillOn: { answers.next(\.autoFill) }, isKeyboardAdded: { answers.next(\.keyboard) }
            ),
            pauses: [], watchPause: .milliseconds(10)
        )
        let watch = Task { await status.watch() }
        defer { watch.cancel() }
        try? await Task.sleep(for: .milliseconds(30))
        #expect(!status.isKeyboardAdded)

        answers.keyboard = [true]
        let deadline = ContinuousClock.now + .seconds(5)
        while !status.isKeyboardAdded, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(status.isKeyboardAdded)
    }
}
