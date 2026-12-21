// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Concurrent sync ingest never clobbers local double-copy echo state")
struct IngestSyncReentrancyTests {
    private final class BlockingResolver: SourceAppResolving, @unchecked Sendable {
        /// Serializes gate state across the StorageService actor and test task.
        private let lock = NSLock()
        private let targetBundleID: String
        private var enteredContinuation: CheckedContinuation<Void, Never>?
        private var releaseContinuation: CheckedContinuation<Void, Never>?
        private var didEnter = false
        private var didRelease = false

        init(blockingBundleID: String) {
            targetBundleID = blockingBundleID
        }

        func waitUntilEntered() async {
            await withCheckedContinuation { continuation in
                let already = lock.withLock { () -> Bool in
                    if didEnter { return true }
                    enteredContinuation = continuation
                    return false
                }
                if already { continuation.resume() }
            }
        }

        func release() {
            let continuation = lock.withLock { () -> CheckedContinuation<Void, Never>? in
                didRelease = true
                let c = releaseContinuation
                releaseContinuation = nil
                return c
            }
            continuation?.resume()
        }

        func resolve(bundleID: String) async -> SourceAppRecord {
            if bundleID == targetBundleID {
                let entered = lock.withLock { () -> CheckedContinuation<Void, Never>? in
                    didEnter = true
                    let c = enteredContinuation
                    enteredContinuation = nil
                    return c
                }
                entered?.resume()
                await withCheckedContinuation { continuation in
                    let already = lock.withLock { () -> Bool in
                        if didRelease { return true }
                        releaseContinuation = continuation
                        return false
                    }
                    if already { continuation.resume() }
                }
            }
            return SourceAppRecord(
                bundleID: bundleID, displayName: bundleID, iconData: Data(), dominantColorHex: "#2F8B4C"
            )
        }
    }

    private final class ClockBox: @unchecked Sendable {
        /// Guarded test clock advanced deterministically between test steps.
        private let lock = NSLock()
        private var value: Date

        init(_ initial: Date) {
            value = initial
        }

        var now: Date {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }
    }

    private func textCapture(_ text: String, at date: Date) -> PasteboardCapture {
        let data = Data(text.utf8)
        return PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text",
            payload: data,
            payloadString: text,
            timestamp: date,
            contentHash: data.sha256Hex
        )
    }

    @Test("an interleaved remote sync insert finishing during a double-⌘C never loses the append")
    func whenRemoteSyncInterleavesWithLocalCopy_thenDoubleCopyStillAppends() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let resolver = BlockingResolver(blockingBundleID: "com.example.RemoteSlowApp")
        let clockBox = ClockBox(Date(timeIntervalSince1970: 1_800_000_000))
        var env = StorageEnvironment.live()
        env.sourceApps = resolver
        env.clock = { clockBox.now }
        let service = StorageService(modelContainer: container, environment: env)

        // Seed an initial local clip ("first").
        try await service.ingest(textCapture("first", at: clockBox.now))

        // Build a remote sync record (older than "first") whose bundle ID blocks inside `resolver.resolve`.
        clockBox.now += 10
        let remoteID = UUID()
        let remotePayload = Data("from other mac".utf8)
        var remoteMeta = SyncItemRecord(
            id: remoteID,
            plainHash: remotePayload.sha256Hex,
            mimeType: "public.utf8-plain-text",
            timestamp: clockBox.now - 100
        )
        remoteMeta.sourceBundleID = "com.example.RemoteSlowApp"
        remoteMeta.sourceAppName = "RemoteSlowApp"
        remoteMeta.curation.isNSFW = false
        remoteMeta.curation.copiedAt = clockBox.now - 100
        let stamp = SyncStamp(wallMillis: 1_800_000_005_000, counter: 1, deviceID: "other-mac")
        let record = try SyncRecord(
            kind: .item,
            sequence: 1,
            stamp: stamp,
            metadata: SyncRecord.encode(remoteMeta),
            payload: remotePayload
        )
        let syncTask = Task {
            try await service.applySync([record])
        }

        // Wait until `insertRemote` suspends inside `resolver.resolve`.
        await resolver.waitUntilEntered()

        // While sync is suspended, the user presses ⌘C on "second" (first press of double-⌘C).
        clockBox.now += 1
        try await service.ingest(textCapture("second", at: clockBox.now))

        // Sync resumes and finishes inserting the remote clip.
        resolver.release()
        _ = try await syncTask.value

        // Within 2 seconds, the second ⌘C triggers `appendToLatest` with "second".
        clockBox.now += 0.3
        try await service.appendToLatest(textCapture("second", at: clockBox.now))

        // Expect "first\nsecond" merged and NO standalone echo clip "second".
        let context = ModelContext(container)
        let items = try context.fetch(FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(
            \.timestamp,
            order: .reverse
        )]))
        let texts = items.compactMap { $0.blob?.decryptedData().flatMap { String(data: $0, encoding: .utf8) } }
        #expect(texts.contains("first\nsecond"), "expected double-copy append to merge into 'first', got \(texts)")
        #expect(!texts.contains("second"), "double-copy echo clip should have been dropped, got \(texts)")
    }
}
