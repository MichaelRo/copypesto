// SPDX-License-Identifier: MIT
import Foundation
import Observation
import PestoCore

enum WelcomeStep: Int, CaseIterable {
    case keep = 1
    case choices
    case sync

    var next: WelcomeStep? {
        WelcomeStep(rawValue: rawValue + 1)
    }

    var previous: WelcomeStep? {
        WelcomeStep(rawValue: rawValue - 1)
    }
}

/// Where the welcome is (ADR 0057). Link previews are switched on when the second step appears, with the switch in
/// view, and only where nothing is stored: the first step, or a welcome skipped there, leaves them off. The person
/// moves by Continue, a swipe or a dot, and a dot reaches only a step already shown (ADR 0098).
@MainActor
@Observable
final class WelcomeModel {
    static let stepCount = WelcomeStep.allCases.count

    private var navigation = StepNavigation(stepCount: WelcomeModel.stepCount)
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
    }

    var step: WelcomeStep {
        WelcomeStep(rawValue: navigation.current) ?? .keep
    }

    var furthestStep: WelcomeStep {
        WelcomeStep(rawValue: navigation.furthest) ?? .keep
    }

    var canGoBack: Bool {
        step.previous != nil
    }

    var stepValue: String {
        String(localized: "Step \(step.rawValue) of \(Self.stepCount)")
    }

    func canJump(to target: WelcomeStep) -> Bool {
        navigation.canJump(to: target.rawValue)
    }

    func goToNextStep() {
        moved(navigation.advance())
    }

    func goToPreviousStep() {
        moved(navigation.retreat())
    }

    func jump(to target: WelcomeStep) {
        moved(navigation.jump(to: target.rawValue))
    }

    func swipe(_ swipe: StepSwipe) {
        switch swipe {
        case .next: goToNextStep()
        case .previous: goToPreviousStep()
        }
    }

    func adjust(_ adjustment: StepNavigation.Adjustment) {
        moved(navigation.adjust(adjustment))
    }

    private func moved(_ didMove: Bool) {
        guard didMove else { return }
        if step == .choices, !defaults.hasValue(for: Setting.linkPreviews) {
            defaults.set(true, for: Setting.linkPreviews)
        }
    }
}
