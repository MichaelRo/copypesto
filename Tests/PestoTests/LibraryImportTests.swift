// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData
import Testing
@testable import Pesto

/// Hands over one clip at a time, and waits before the clip a test wants to stop at.
private actor PacedSource: ImportRecordSource {
    private let texts: [String]
    private let pauseAt: Int?
    private let failsAt: Int?
    private var waiting: CheckedContinuation<Void, Never>?
    private var isReleased = false
    private(set) var isPaused = false
    private(set) var discards = 0

    init(_ texts: [String], pauseAt: Int? = nil, failsAt: Int? = nil) {
        self.texts = texts
        self.pauseAt = pauseAt
        self.failsAt = failsAt
    }

    func batch(for entries: ArraySlice<PasteImportPlan.Entry>) async throws -> ImportBatch {
        let index = Int(entries.first?.snippetKey ?? 0)
        if index == failsAt { throw CocoaError(.fileReadCorruptFile) }
        if index == pauseAt, !isReleased {
            isPaused = true
            await withCheckedContinuation { waiting = $0 }
        }
        let record = PasteImportRecord(
            pinboard: nil, title: nil, timestamp: .now, sourceBundleID: nil,
            representations: [.init(
                uti: "public.utf8-plain-text", dataBase64: Data(texts[index].utf8).base64EncodedString()
            )]
        )
        return ImportBatch(records: [record], undecodable: 0, read: 1, bytes: 1)
    }

    func release() {
        isReleased = true
        waiting?.resume()
        waiting = nil
    }

    func discard() {
        discards += 1
    }
}

extension HostedGlobals {
    @Suite("Importing another app's library from Settings", .serialized)
    @MainActor
    struct LibraryImportTests {
        private func preview(_ count: Int, _ source: PacedSource) -> ImportPreview {
            var planner = PasteImportPlanner()
            for index in 0..<count {
                planner.addHistory(.init(
                    snippetKey: Int64(index), dataKey: Int64(index), bytes: 1,
                    timestamp: .now.addingTimeInterval(-Double(index)), pinboard: nil
                ))
            }
            let plan = planner.plan(
                retention: RetentionPolicy(maxAge: .infinity, maxItemCount: 1_000_000, maxTotalBytes: .max)
            )
            return ImportPreview(appName: "Maccy", plan: plan, source: source)
        }

        private func waitUntil(_ isTrue: () async -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(10)
            while await !isTrue(), ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(await isTrue())
        }

        @Test("a finished import says how many came in and is ready for the next")
        func whenItFinishes_thenItSaysWhatCameIn() async throws {
            let container = try ModelContainerSetup.makeInMemory()
            let model = LibraryImport()

            await model.start(
                preview(3, PacedSource(["a", "b", "c"])), includingHistory: true, into: container, undoHistory: nil
            )?.value

            #expect(!model.isRunning && model.message == "3 clips imported.")
            #expect(model.importedThisSession == [.maccy: 3])
            #expect(try ModelContext(container).fetchCount(FetchDescriptor<ClipboardItem>()) == 3)
        }

        @Test("stopping keeps what came in, says so, and is one Undo")
        func whenStopped_thenWhatCameInStays() async throws {
            let container = try ModelContainerSetup.makeInMemory()
            let history = UndoHistory()
            let source = PacedSource(["a", "b", "c", "d"], pauseAt: 2)
            let model = LibraryImport()
            let task = model.start(preview(4, source), includingHistory: true, into: container, undoHistory: history)
            try await waitUntil { await source.isPaused }
            #expect(model.progress == .init(done: 2, total: 4))

            model.stop()
            #expect(model.isRunning && model.isStopping)
            await source.release()
            await task?.value

            #expect(!model.isRunning && !model.isStopping)
            #expect(model.message == "Stopped. 2 clips came in, and Undo takes them back.")
            #expect(try ModelContext(container).fetchCount(FetchDescriptor<ClipboardItem>()) == 2)
            #expect(history.entryCount == 1)
            #expect(await source.discards == 1)
        }

        @Test("Stop before the first clip, and a failure before it, say that nothing came in or to try again")
        func whenNothingCameIn_thenSaidSo() async throws {
            let container = try ModelContainerSetup.makeInMemory()
            let source = PacedSource(["a"], pauseAt: 0)
            let model = LibraryImport()
            let task = model.start(preview(1, source), includingHistory: true, into: container, undoHistory: nil)
            try await waitUntil { await source.isPaused }
            model.stop()
            await source.release()
            await task?.value
            #expect(model.message == "Stopped. Nothing came in.")

            await model.start(
                preview(1, PacedSource(["a"], failsAt: 0)), includingHistory: true, into: container, undoHistory: nil
            )?.value
            #expect(model.message == "Couldn\u{2019}t import from that library. Try again.")
        }

        @Test("a failure part way says how many came in, one or many, and whether Undo takes them back")
        func whenItFailsPartWay_thenItSaysWhatStays() async throws {
            let container = try ModelContainerSetup.makeInMemory()
            let model = LibraryImport()

            await model.start(
                preview(2, PacedSource(["a", "b"], failsAt: 1)), includingHistory: true, into: container,
                undoHistory: UndoHistory()
            )?.value

            #expect(model.message
                == "Couldn\u{2019}t finish importing. 1 clip came in, and Undo takes it back.")
            var many = PasteMigrator.Summary(imported: 300)
            many.isUndoable = false
            #expect(LibraryImport.message(forInterrupted: many, wasStopped: true)
                == "Stopped. 300 clips came in and stay in Pesto.")
        }

        @Test("a wipe of the history waits until a running import has ended")
        func whenHistoryIsWiped_thenTheImportEndsFirst() async throws {
            let container = try ModelContainerSetup.makeInMemory()
            let source = PacedSource(["a", "b"], pauseAt: 1)
            let model = LibraryImport()
            model.start(preview(2, source), includingHistory: true, into: container, undoHistory: nil)
            try await waitUntil { await source.isPaused }

            let wipe = Task { await model.stopAndWait() }
            try await waitUntil { model.isStopping }
            #expect(model.isRunning)
            await source.release()
            await wipe.value

            #expect(!model.isRunning)
            #expect(try ModelContext(container).fetchCount(FetchDescriptor<ClipboardItem>()) == 1)
        }

        @Test("a second import waits for its turn: it is refused, and its copy of the library is removed")
        func whenOneIsRunning_thenASecondIsRefused() async throws {
            let container = try ModelContainerSetup.makeInMemory()
            let first = PacedSource(["a"], pauseAt: 0)
            let second = PacedSource(["b"])
            let model = LibraryImport()
            let task = model.start(preview(1, first), includingHistory: true, into: container, undoHistory: nil)
            try await waitUntil { await first.isPaused }

            #expect(model.start(preview(1, second), includingHistory: true, into: container, undoHistory: nil) == nil)
            try await waitUntil { await second.discards == 1 }
            await first.release()
            await task?.value

            #expect(model.message == "1 clip imported.")
        }
    }
}
