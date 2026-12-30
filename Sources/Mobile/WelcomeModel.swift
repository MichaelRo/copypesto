// SPDX-License-Identifier: MIT
import Foundation
import Observation
import PestoCore

enum WelcomeStep: Int, CaseIterable {
    case keep = 1
    case setup

    var previous: WelcomeStep? {
        WelcomeStep(rawValue: rawValue - 1)
    }
}

/// Where the two-page iPhone and iPad welcome is (ADR 0012). On a brand-new install, moving from step one to step two
/// applies `OnboardingDefaults.applyOnce` (link previews, Universal Clipboard, and 90-day retention) right before the
/// switches appear in view; skipping on step one or reopening Show Welcome Screen later leaves stored choices intact.
@MainActor
@Observable
final class WelcomeModel {
    static let stepCount = WelcomeStep.allCases.count

    private var navigation = StepNavigation(stepCount: WelcomeModel.stepCount)
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let isFirstRun: Bool
    @ObservationIgnored private let isLive: Bool

    init(
        defaults: UserDefaults = AppDefaults.store,
        isFirstRun: Bool = true,
        isLive: Bool? = nil
    ) {
        self.defaults = defaults
        self.isFirstRun = isFirstRun
        self.isLive = isLive ?? (LaunchMode.current == .normal || defaults.value(for: Setting.uitestShowsWelcome))
    }

    var step: WelcomeStep {
        WelcomeStep(rawValue: navigation.current) ?? .keep
    }

    var canGoBack: Bool {
        step.previous != nil
    }

    func goToNextStep() {
        moved(navigation.advance())
    }

    func goToPreviousStep() {
        moved(navigation.retreat())
    }

    func swipe(_ swipe: StepSwipe) {
        switch swipe {
        case .next: goToNextStep()
        case .previous: goToPreviousStep()
        }
    }

    private func moved(_ didMove: Bool) {
        guard didMove else { return }
        if step == .setup {
            OnboardingDefaults.applyOnce(defaults: defaults, isLive: isLive, alreadyOnboarded: !isFirstRun)
        }
    }
}
