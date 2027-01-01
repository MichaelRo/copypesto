// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

/// Gives one test settings of its own. Every hosted test shares one settings file otherwise, and a collection lock
/// written there read back empty in some runs on GitHub's machines.
struct IsolatedDefaultsTrait: TestTrait, TestScoping {
    func provideScope(
        for _: Test, testCase _: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        try await AppDefaults.withIsolatedStore { try await function() }
    }
}

extension Trait where Self == IsolatedDefaultsTrait {
    static var isolatedDefaults: Self {
        Self()
    }
}
