// SPDX-License-Identifier: MIT
#if !os(macOS)
import Foundation
import Synchronization
import Testing
@testable import PestoCore

@Suite("iOS sync folder watcher presenter lifecycle", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct SyncIOSWatcherTests {
    let time = TimeBox()

    private func waitForPresenter(matching predicate: (any NSFilePresenter) -> Bool, present: Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if NSFileCoordinator.filePresenters.contains(where: predicate) == present {
                return true
            }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return NSFileCoordinator.filePresenters.contains(where: predicate) == present
    }

    @Test("iOS SyncFolderWatcher start under immediate coordinated writes never deadlocks and unregisters cleanly")
    func whenIOSWatcherStartsUnderImmediateCoordinatedWrites_thenDoesNotDeadlock() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-ios-watch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        for iteration in 0..<20 {
            let watcher = SyncFolderWatcher(url: dir) {}
            watcher.start()
            let target = dir.appendingPathComponent("write-\(iteration).bin")
            try await Task.detached {
                try SyncFolderService.defaultWriteData(Data("payload-\(iteration)".utf8), to: target)
            }.value
            watcher.stop()
            #expect(FileManager.default.fileExists(atPath: target.path))
        }

        let cleaned = await waitForPresenter(
            matching: { $0.presentedItemURL?.standardizedFileURL == dir.standardizedFileURL },
            present: false
        )
        #expect(cleaned)
    }

    @Test("dropping SyncFolderService without stop unregisters its registered iOS file presenter")
    func whenSyncFolderServiceDeallocatesWithoutStop_thenIOSWatcherUnregisters() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-ios-deinit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let serviceLayout = SyncFolderLayout(root: dir)
        do {
            let site = try SyncSite(name: "ios-a", layout: serviceLayout, time: time)
            site.service.start()
            let registered = await waitForPresenter(
                matching: { $0.presentedItemURL?.standardizedFileURL == dir.standardizedFileURL },
                present: true
            )
            #expect(registered)
        }

        let cleaned = await waitForPresenter(
            matching: { $0.presentedItemURL?.standardizedFileURL == dir.standardizedFileURL },
            present: false
        )
        #expect(cleaned)
    }

    @Test("iOS SyncFolderWatcher registers and unregisters even while presentedItemOperationQueue is suspended")
    func whenPresentedItemQueueIsSuspended_thenIOSWatcherStillRegistersAndUnregisters() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-ios-queue-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let watcher = SyncFolderWatcher(url: dir) {}
        watcher.presentedItemOperationQueue.isSuspended = true
        defer { watcher.presentedItemOperationQueue.isSuspended = false }

        watcher.start()
        #expect(await waitForPresenter(matching: { $0 === watcher }, present: true))

        watcher.stop()
        #expect(await waitForPresenter(matching: { $0 === watcher }, present: false))
    }

    @Test("iOS SyncFolderWatcher handles repeated start, stop before start, restart, and suppresses stopped callbacks")
    func whenWatcherTogglesAndRestarts_thenStateMachineAndCallbacksStayConsistent() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-ios-cycle-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let callbacks = Mutex(0)
        let watcher = SyncFolderWatcher(url: dir) {
            callbacks.withLock { $0 += 1 }
        }
        defer { watcher.stop() }

        watcher.stop()
        watcher.presentedItemDidChange()
        #expect(callbacks.withLock { $0 } == 0)

        watcher.start()
        watcher.start()
        #expect(await waitForPresenter(matching: { $0 === watcher }, present: true))
        watcher.presentedSubitemDidAppear(at: dir.appendingPathComponent("a"))
        #expect(callbacks.withLock { $0 } == 1)

        watcher.stop()
        watcher.presentedSubitemDidChange(at: dir.appendingPathComponent("b"))
        #expect(callbacks.withLock { $0 } == 1)
        #expect(await waitForPresenter(matching: { $0 === watcher }, present: false))

        watcher.start()
        #expect(await waitForPresenter(matching: { $0 === watcher }, present: true))
        watcher.presentedItemDidChange()
        #expect(callbacks.withLock { $0 } == 2)

        watcher.stop()
        #expect(await waitForPresenter(matching: { $0 === watcher }, present: false))
    }

    @Test("FolderProbe honors init and mutated custom writeData overrides while default coordinates with presenter")
    func whenFolderProbeWriteDataIsOverriddenOrDefault_thenRoutesCorrectly() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-ios-probe-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let watcher = SyncFolderWatcher(url: dir) {}
        let defaultURL = dir.appendingPathComponent("default.bin")
        let defaultProbe = SyncFolderService.FolderProbe()
        try defaultProbe.write(Data("default".utf8), to: defaultURL, presenter: watcher)
        #expect(try Data(contentsOf: defaultURL) == Data("default".utf8))

        let initCalls = Mutex(0)
        let initProbe = SyncFolderService.FolderProbe(writeData: { _, _ in
            initCalls.withLock { $0 += 1 }
        })
        try initProbe.write(Data("init".utf8), to: dir.appendingPathComponent("init.bin"), presenter: watcher)
        #expect(initCalls.withLock { $0 } == 1)

        let mutatedCalls = Mutex(0)
        var mutatedProbe = SyncFolderService.FolderProbe()
        mutatedProbe.writeData = { _, _ in
            mutatedCalls.withLock { $0 += 1 }
        }
        try mutatedProbe.write(Data("mutated".utf8), to: dir.appendingPathComponent("mutated.bin"), presenter: watcher)
        #expect(mutatedCalls.withLock { $0 } == 1)
    }

    @Test("SyncFolderService writes segments and heads cleanly on iOS while its file presenter is active")
    func whenSyncFolderServiceWritesWithActiveIOSWatcher_thenCompletesAndUnregisters() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-ios-e2e-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let layout = SyncFolderLayout(root: dir)
        let site = try SyncSite(name: "ios-writer", layout: layout, time: time)
        let made = try SyncGroupManager.create(
            layout: layout, identity: site.identity, keyStore: site.keyStore, now: time.now
        )
        #expect(made.group.epoch == 1)

        site.service.start()
        defer { site.service.stop() }
        let presenter = try #require(site.service.activeFilePresenter)
        #expect(await waitForPresenter(matching: { $0 === presenter }, present: true))

        try await site.storage.ingest(.text("ios synced clip"))
        await site.service.syncNow()

        let segments = SyncFolderService.segmentNames(in: layout.log("ios-writer"))
        #expect(!segments.isEmpty)
        #expect(FileManager.default.fileExists(atPath: layout.head("ios-writer").path))

        site.service.stop()
        #expect(await waitForPresenter(matching: { $0 === presenter }, present: false))
    }
}
#endif
