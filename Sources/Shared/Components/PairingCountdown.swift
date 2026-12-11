// SPDX-License-Identifier: MIT
import SwiftUI

/// The time a pairing code has left, ticking each second (ADR 0121). VoiceOver reads the minutes and that the code
/// works once, and hears the minutes again each time a whole minute passes, without its focus moving.
struct PairingCountdown: View {
    let expiresAt: Date
    /// A fixed clock for pictures; the countdown ticks on its own otherwise.
    var now: Date?

    static func minutesLeft(_ seconds: Int) -> Int {
        max(1, (seconds + 59) / 60)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = max(0, Int(expiresAt.timeIntervalSince(now ?? context.date).rounded(.up)))
            let minutes = Self.minutesLeft(left)
            Text("Expires in \(Duration.seconds(left).formatted(.time(pattern: .minuteSecond))) \u{00B7} Works once")
                .monospacedDigit()
                .accessibilityLabel(
                    Text(CountText.pairingCodeMinutesLeft(minutes)) + Text(verbatim: ". ") + Text("Works once")
                )
                .onChange(of: minutes) { old, new in
                    if new < old, left > 0 { Announcer.announce(CountText.pairingCodeMinutesLeft(new)) }
                }
        }
    }
}
