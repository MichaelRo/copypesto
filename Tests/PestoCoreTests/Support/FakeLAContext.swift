// SPDX-License-Identifier: MIT
import Foundation
import LocalAuthentication
import Synchronization
@testable import PestoCore

final class FakeLAContext: LAContextEvaluating, Sendable {
    let biometryType: LABiometryType
    let canEvaluateResult: Bool
    let canEvaluateError: LAError.Code?
    let evaluateResult: Result<Bool, any Error>
    let recordedPolicies = Mutex<[LAPolicy]>([])
    let recordedReasons = Mutex<[String]>([])

    init(
        biometryType: LABiometryType = .none,
        canEvaluateResult: Bool = true,
        canEvaluateError: LAError.Code? = nil,
        evaluateResult: Result<Bool, any Error> = .success(true)
    ) {
        self.biometryType = biometryType
        self.canEvaluateResult = canEvaluateResult
        self.canEvaluateError = canEvaluateError
        self.evaluateResult = evaluateResult
    }

    func canEvaluatePolicy(_ policy: LAPolicy, error: NSErrorPointer) -> Bool {
        recordedPolicies.withLock { $0.append(policy) }
        if let canEvaluateError {
            error?.pointee = NSError(domain: LAError.errorDomain, code: canEvaluateError.rawValue)
        }
        return canEvaluateResult
    }

    func evaluatePolicy(_ policy: LAPolicy, localizedReason: String) async throws -> Bool {
        recordedPolicies.withLock { $0.append(policy) }
        recordedReasons.withLock { $0.append(localizedReason) }
        return try evaluateResult.get()
    }
}
