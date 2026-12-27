// SPDX-License-Identifier: MIT
import LocalAuthentication

public struct LockMethod: Equatable, Sendable {
    public let biometryType: LABiometryType

    public init(biometryType: LABiometryType) {
        self.biometryType = biometryType
    }

    public static func current() -> LockMethod {
        current(in: LAContext())
    }

    /// A Mac can name a biometry it cannot use: one with no finger enrolled, a closed lid or a virtual machine. Only
    /// one that answers now is named, or one locked after too many tries, which the password brings back.
    /// `biometryType` is only filled in once the policy has been evaluated.
    static func current(in context: any LAContextEvaluating) -> LockMethod {
        var error: NSError?
        let answers = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        guard answers || error?.code == LAError.biometryLockout.rawValue else {
            return LockMethod(biometryType: .none)
        }
        return LockMethod(biometryType: context.biometryType)
    }

    public var name: String {
        switch biometryType {
        case .touchID: "Touch ID"
        case .faceID: "Face ID"
        case .opticID: "Optic ID"
        default: "your password"
        }
    }

    public var symbolName: String {
        switch biometryType {
        case .touchID: "touchid"
        case .faceID: "faceid"
        case .opticID: "opticid"
        default: "lock.fill"
        }
    }

    public var unlockTitle: String {
        "Unlock with \(name)"
    }

    public var settingsToggleTitle: String {
        "Lock history with \(name)"
    }
}
