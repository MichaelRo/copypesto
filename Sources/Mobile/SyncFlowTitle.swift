// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// What a step of the sync flow is called: a few words that fit between the bar's two buttons, and the whole question
/// as the page's first line when it names a device or needs a sentence.
struct SyncFlowTitle: Equatable {
    let bar: String
    let question: String?

    /// `pending` is the device whose scan of this one's code waits for an answer.
    init(flow: SyncFlow, pending: SyncPendingJoin?, device: SyncDeviceKind) {
        if let name = Self.deviceToAllow(flow, pending) {
            bar = String(localized: "New Device")
            question = String(localized: "Allow \(SyncDeviceName.quoted(name)) to join?")
        } else {
            bar = Self.bar(flow, device)
            question = flow == .codeScannedTwice ? String(localized: "Two devices scanned this code") : nil
        }
    }

    private static func bar(_ flow: SyncFlow, _ device: SyncDeviceKind) -> String {
        switch flow {
        case .idle, .setUp: String(localized: "Turn On Sync")
        case .joinOffer: String(localized: "Join Your Sync")
        case .iCloudKeychainOff: String(localized: "iCloud Keychain Is Off")
        case .waitingForPeer(.join): String(localized: "Add a Device")
        case .needsKey, .waitingForApproval, .waitingForPeer: needsKey(device)
        case .codeExpired: String(localized: "Code Expired")
        case .showingCode, .allowScanned, .codeScannedTwice: String(localized: "Pairing Code")
        case .chooseApprover: String(localized: "Choose a Device")
        case .pairing: String(localized: "Check These Words")
        case .enterRecoveryKey: String(localized: "Recovery Key")
        case .recoveryKey: String(localized: "Your Recovery Key")
        case .failed: String(localized: "Sync Needs Attention")
        }
    }

    private static func deviceToAllow(_ flow: SyncFlow, _ pending: SyncPendingJoin?) -> String? {
        switch flow {
        case let .allowScanned(name, _): name
        case .showingCode: pending.flatMap { $0.byCode ? $0.request.name : nil }
        default: nil
        }
    }

    private static func needsKey(_ device: SyncDeviceKind) -> String {
        String(localized: "This \(device.name) Needs the Key")
    }
}
