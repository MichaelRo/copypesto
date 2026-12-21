// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData
import Testing
@testable import Pesto

/// Uses a private notification centre and name, so the real distributed "screen is locked" notification (which other
/// apps listen to) is never posted from a test.
@Suite("Clear history when the screen locks", .serialized)
@MainActor
struct ScreenLockClearingTests {
    private let center = NotificationCenter()
    private let name = Notification.Name("io.pesto.tests.screenLocked.\(UUID().uuidString)")

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var times: Int {
            lock.withLock { value }
        }

        func increment() {
            lock.withLock { value += 1 }
        }
    }

    private func waitForCount(_ counter: Counter, _ expected: Int) async {
        for _ in 0..<50 where counter.times < expected {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("with the setting on, locking the screen clears history once per lock")
    func whenEnabled_thenClearsOnEachLock() async {
        let counter = Counter()
        let clearing = ScreenLockClearing(
            center: center,
            name: name,
            isEnabled: { true },
            clear: { counter.increment() }
        )

        center.post(name: name, object: nil)
        await waitForCount(counter, 1)
        center.post(name: name, object: nil)
        await waitForCount(counter, 2)

        #expect(counter.times == 2)
        clearing.stop()
    }

    @Test("with the setting off, locking the screen leaves history alone")
    func whenDisabled_thenNothingCleared() async {
        let counter = Counter()
        let clearing = ScreenLockClearing(
            center: center,
            name: name,
            isEnabled: { false },
            clear: { counter.increment() }
        )

        center.post(name: name, object: nil)
        try? await Task.sleep(for: .milliseconds(300))

        #expect(counter.times == 0)
        clearing.stop()
    }

    @Test("the setting is read at the moment of the lock, not when the observer was created")
    func whenSettingChanges_thenLatestValueUsed() async {
        let counter = Counter()
        let enabled = Counter()
        let clearing = ScreenLockClearing(center: center, name: name, isEnabled: { enabled.times > 0 }, clear: {
            counter.increment()
        })

        center.post(name: name, object: nil)
        try? await Task.sleep(for: .milliseconds(200))
        enabled.increment()
        center.post(name: name, object: nil)
        await waitForCount(counter, 1)

        #expect(counter.times == 1)
        clearing.stop()
    }

    @Test("after stop, locks are ignored")
    func whenStopped_thenNothingCleared() async {
        let counter = Counter()
        let clearing = ScreenLockClearing(
            center: center,
            name: name,
            isEnabled: { true },
            clear: { counter.increment() }
        )
        clearing.stop()

        center.post(name: name, object: nil)
        try? await Task.sleep(for: .milliseconds(300))

        #expect(counter.times == 0)
    }
}

extension HostedGlobals {
    @Suite("Clear on lock and quit lowers auto-backup baseline", .serialized)
    @MainActor
    struct ClearHistoryBaselineTests {
        @Test("clearing non-pinned clips on lock or quit lowers the auto-backup baseline by the count removed")
        func whenClearNonPinnedAndTempFilesRuns_thenAutoBackupBaselineDropsByRemovedCount() async throws {
            let settings = AutoBackupSettings()
            let previousBaseline = settings.lastClipCount
            defer { settings.lastClipCount = previousBaseline }

            let container = try ModelContainerSetup.makeInMemory()
            let service = StorageService(modelContainer: container, environment: .testing())
            for text in ["one", "two", "three"] {
                let data = Data(text.utf8)
                try await service.ingest(PasteboardCapture(
                    typeIdentifier: "public.utf8-plain-text",
                    payload: data,
                    payloadString: text,
                    contentHash: data.sha256Hex
                ))
            }
            // Pin one clip so only 2 non-pinned clips are removed.
            let items = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
            let pinnedID = try #require(items.first).id
            try await service.togglePinned(id: pinnedID)

            settings.lastClipCount = 10
            let delegate = AppDelegate()
            delegate.storageService = service
            await delegate.clearNonPinnedAndTempFiles("Screen lock test")

            #expect(settings.lastClipCount == 8)
            let remaining = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
            #expect(remaining.count == 1)
        }
    }
}
