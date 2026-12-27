// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("OnboardingProgress")
struct OnboardingProgressTests {
    @Test("the welcome has two pages, numbered one and two")
    func whenCounted_thenTwoPages() {
        #expect(OnboardingProgress.Screen.allCases.map(\.rawValue) == [1, 2])
    }

    @Test("a new install starts on the first page, and so does a Mac where everything is already set up", arguments: [
        false, true
    ])
    func whenItOpens_thenTheFirstPageShows(keyReady: Bool) {
        #expect(OnboardingProgress(keyReady: keyReady).screen == .welcome)
    }

    @Test("the first page stays until the encryption key exists, even when the person moved on")
    func whenKeyIsMissing_thenTheFirstPageStays() {
        #expect(OnboardingProgress(keyReady: false, movedOn: true).screen == .welcome)
    }

    @Test("with the key, moving on shows the practice page, and Back returns")
    func whenMovedOn_thenPractice_andBackReturns() {
        var progress = OnboardingProgress(keyReady: true, movedOn: true)
        #expect(progress.screen == .practice)
        #expect(progress.canStepBack)

        progress.stepBack()

        #expect(progress.screen == .welcome)
        #expect(!progress.canStepBack)
    }

    @Test("Back on the first page changes nothing")
    func whenSteppedBackOnTheFirstPage_thenNothingChanges() {
        var progress = OnboardingProgress(keyReady: true)

        progress.stepBack()

        #expect(progress == OnboardingProgress(keyReady: true))
    }
}
