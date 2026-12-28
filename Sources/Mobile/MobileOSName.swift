// SPDX-License-Identifier: MIT
import UIKit

/// Returns `"iPadOS"` on iPad and `"iOS"` on iPhone so user-facing copy matches the device the person is holding.
@MainActor
enum MobileOSName {
    static var current: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "iPadOS" : "iOS"
    }
}
