// SPDX-License-Identifier: MIT
import Foundation

public enum OnboardingDefaults {
    public static let newInstallRetentionDays = 90

    public static func applyOnce(
        defaults: UserDefaults = AppDefaults.store,
        isLive: Bool = LaunchMode.current.usesSystemIntegrations,
        alreadyOnboarded: Bool? = nil
    ) {
        guard isLive, !defaults.value(for: Setting.onboardingDefaultsOffered) else { return }
        // Marked even when onboarding was already done so a returning install never gets prompted defaults later.
        defer { defaults.set(true, for: Setting.onboardingDefaultsOffered) }
        guard !(alreadyOnboarded ?? defaults.value(for: Setting.hasOnboarded)) else { return }
        if !defaults.hasValue(for: Setting.linkPreviews) {
            defaults.set(true, for: Setting.linkPreviews)
        }
        if !defaults.hasValue(for: Setting.keepsRemoteCopies) {
            defaults.set(true, for: Setting.keepsRemoteCopies)
        }
        // Only ever lengthened, and only for a new install: a shorter default would delete clips (ADR 0012).
        if !defaults.hasValue(for: Setting.retentionDays) {
            defaults.set(newInstallRetentionDays, for: Setting.retentionDays)
        }
    }
}
