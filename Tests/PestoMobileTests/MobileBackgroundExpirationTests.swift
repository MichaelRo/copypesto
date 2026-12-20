// SPDX-License-Identifier: MIT
import Foundation
import Synchronization
import Testing
@testable import PestoMobile

@Suite("Background refresh expiration handler isolation")
struct MobileBackgroundExpirationTests {
    private static func isOnMainThread() -> Bool {
        Thread.isMainThread
    }

    @Test("expirationHandler runs safely from a nonisolated background thread without trapping")
    func whenExpirationHandlerInvokedOffMainActor_thenCancelsAndRunsMainCleanup() async throws {
        let cancelled = Mutex(false)
        let expiredOnMain = Mutex(false)
        let handler = MobileAppState.expirationHandler(
            cancel: { cancelled.withLock { $0 = true } },
            onMainExpire: {
                #expect(Self.isOnMainThread())
                expiredOnMain.withLock { $0 = true }
            }
        )

        await Task.detached {
            #expect(!Self.isOnMainThread())
            handler()
        }.value

        try await Task.sleep(for: .milliseconds(100))
        #expect(cancelled.withLock { $0 } == true)
        #expect(expiredOnMain.withLock { $0 } == true)
    }
}
