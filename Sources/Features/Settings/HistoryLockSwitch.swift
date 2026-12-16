// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

enum HistoryLockSwitch {
    /// The one way a switch turns the History Lock on or off: on asks only that authentication exists, off asks the
    /// person to authenticate (it must not need only a click). Settings and Review Your Setup both bind through it.
    static func binding(_ stored: Binding<Bool>) -> Binding<Bool> {
        Binding(
            get: { stored.wrappedValue },
            set: { wantsOn in
                guard !wantsOn, stored.wrappedValue else {
                    guard !wantsOn || HistoryLockPolicy.canSwitchOn(using: UserAuthenticator.current) else { return }
                    stored.wrappedValue = wantsOn
                    if wantsOn { HistoryLockPolicy.lockWasSwitchedOn() }
                    return
                }
                Task { @MainActor in
                    if await HistoryLockPolicy.permitsTurningLockOff(
                        using: UserAuthenticator.current, reason: "Turn off the history lock"
                    ) {
                        stored.wrappedValue = false
                    }
                }
            }
        )
    }
}
