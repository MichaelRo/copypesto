// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
import UIKit
import UniformTypeIdentifiers
import WidgetKit
@testable import PestoCore
@testable import PestoMobile

@Suite("iOS lock, Quick Insert, keyboard, and widget hardening")
@MainActor
struct MobileAuditHardeningTests {
    private final class Gate: @unchecked Sendable {
        private let enteredStream: AsyncStream<Void>
        private let enteredContinuation: AsyncStream<Void>.Continuation
        private let releaseStream: AsyncStream<Void>
        private let releaseContinuation: AsyncStream<Void>.Continuation

        init() {
            let entered = AsyncStream<Void>.makeStream()
            enteredStream = entered.stream
            enteredContinuation = entered.continuation
            let release = AsyncStream<Void>.makeStream()
            releaseStream = release.stream
            releaseContinuation = release.continuation
        }

        func signalEntered() {
            enteredContinuation.yield()
            enteredContinuation.finish()
        }

        func waitEntered() async {
            for await _ in enteredStream {}
        }

        func release() {
            releaseContinuation.yield()
            releaseContinuation.finish()
        }

        func waitRelease() async {
            for await _ in releaseStream {}
        }
    }

    @Test("SEC-002: locking during an in-flight quick-insert thumbnail sync never overwrites the locked set")
    func whenLockedDuringInFlightThumbSync_thenLockedSetAndEmptySidecarsWin() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-sec002-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let lock = MobileHistoryLock(
            authenticator: StubAuthenticator(succeeds: true),
            grace: AuthenticationGrace(),
            isEnabled: { true },
            timeoutMinutes: { 0 },
            showsClipsOutside: { false }
        )
        let library = try await MobileTestLibrary(lock: lock)
        await library.state.unlockHistory()

        let secrets = InMemorySecretStore()
        let file = QuickInsertFile(root: root)
        let keys = QuickInsertKeyStore(secrets: secrets)
        let target = QuickInsertTarget(file: file, keys: keys, isEnabled: { true }, options: { .init() })
        library.state.quickInsert = target
        _ = try await library.add("ordinary clip")

        let gate = Gate()
        library.state.quickInsertThumbSync = { _, _, thumbs, _ in
            try? FileManager.default.createDirectory(at: thumbs.directory, withIntermediateDirectories: true)
            let stray = Data([0x54, 0x48, 0x55, 0x4D, 0x42])
            try? stray.write(to: thumbs.directory.appendingPathComponent("stray.pestothumb"))
            gate.signalEntered()
            await gate.waitRelease()
        }

        let writeTask = Task { await library.state.writeQuickInsertAsync() }
        await gate.waitEntered()

        // Lock history while the background thumbnail step is suspended.
        library.state.lockHistory()
        gate.release()
        await writeTask.value
        await Task.yield()

        let key = try #require(try keys.key())
        let written = try file.read(with: key)
        #expect(written.isLocked)
        #expect(written.entries.isEmpty)
        let leftoverThumbs = (try? FileManager.default.contentsOfDirectory(atPath: target.thumbs.directory.path)) ?? []
        let leftoverGIFs = (try? FileManager.default.contentsOfDirectory(atPath: target.gifs.directory.path)) ?? []
        #expect(leftoverThumbs.isEmpty)
        #expect(leftoverGIFs.isEmpty)
    }

    @Test("CRA-005: writeQuickInsert does nothing and touches no key while keyRecoveryState is set")
    func whenInKeyRecovery_thenWriteQuickInsertDoesNothing() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-cra005-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let state = MobileAppState(defaults: ThrowawayDefaults.make())
        state.boot(
            openers: .init(clips: { try ModelContainerSetup.makeInMemory() }, inMemory: {
                try ModelContainerSetup.makeInMemory()
            }),
            keyStartupCheck: { _ in .keychainUnavailable }
        )
        #expect(state.keyRecoveryState == .keychainUnavailable)

        let secrets = InMemorySecretStore()
        let file = QuickInsertFile(root: root)
        let keys = QuickInsertKeyStore(secrets: secrets)
        state.quickInsert = QuickInsertTarget(file: file, keys: keys, isEnabled: { true }, options: { .init() })

        state.writeQuickInsert()
        await state.writeQuickInsertAsync()
        #expect(!file.exists)
        #expect(try keys.key() == nil)
    }

    @Test("PERF-006: deleting a clip removes it from the quick-insert file immediately without blocking main actor")
    func whenDeletingClip_thenClipLeavesQuickInsertImmediately() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-perf006-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let library = try await MobileTestLibrary()
        let secrets = InMemorySecretStore()
        let file = QuickInsertFile(root: root)
        let keys = QuickInsertKeyStore(secrets: secrets)
        library.state.quickInsert = QuickInsertTarget(
            file: file, keys: keys, isEnabled: { true }, options: { .init() }
        )

        let targetItem = try await library.add("delete-target")
        _ = try await library.add("keep-me")
        await library.state.writeQuickInsertAsync()

        let key = try #require(try keys.key())
        #expect(try file.read(with: key).entries.contains { $0.id == targetItem.id })

        await library.state.delete([targetItem.id])
        // Immediately after delete returns (before awaiting full background rebuild), deleted clip is already gone.
        let immediate = try file.read(with: key)
        #expect(!immediate.entries.contains { $0.id == targetItem.id })
        #expect(immediate.entries.contains { $0.text == "keep-me" })
    }

    @Test("PLT-002: activate retries keychainUnavailable automatically once the Keychain is reachable")
    func whenBootSawKeychainUnavailable_thenActivateRecovers() async {
        let state = MobileAppState(defaults: ThrowawayDefaults.make())
        state.boot(
            openers: .init(clips: { try ModelContainerSetup.makeInMemory() }, inMemory: {
                try ModelContainerSetup.makeInMemory()
            }),
            keyStartupCheck: { _ in .keychainUnavailable }
        )
        #expect(state.keyRecoveryState == .keychainUnavailable)
        #expect(state.historyStore == nil)

        await state.activate(defaults: ThrowawayDefaults.make(), keyStartupCheck: { _ in .ready })
        #expect(state.keyRecoveryState == nil)
        #expect(state.historyStore != nil)
    }

    @Test("PLT-003: unreadable widget snapshot schedules a 15-minute retry instead of .never")
    func whenWidgetSnapshotUnreadable_thenTimelineRetriesAfter15Minutes() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-plt003-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let file = SealedGroupFile(root: root, format: .widgetSnapshot)
        let writerKeys = SharedFileKeyStore(secrets: InMemorySecretStore(), account: "widget-test")
        let wrongKeys = SharedFileKeyStore(secrets: InMemorySecretStore(), account: "widget-test")

        WidgetSnapshotReader.clearCache()
        #expect(WidgetSnapshotReader.readOutcome(file: file, keys: writerKeys) == .missing)

        let snap = WidgetSnapshot.empty(theme: .brand, at: .now)
        try file.write(snap, with: writerKeys.loadOrCreate())
        #expect(WidgetSnapshotReader.readOutcome(file: file, keys: wrongKeys) == .unreadable)

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let recentTimeline = RecentClipsProvider.timeline(snapshot: nil, now: now, wasUnreadable: true)
        let lockTimeline = LockScreenClipsProvider.timeline(snapshot: nil, now: now, wasUnreadable: true)
        let expectedRetry = now.addingTimeInterval(15 * 60)
        #expect(recentTimeline.policy == .after(expectedRetry))
        #expect(lockTimeline.policy == .after(expectedRetry))
    }

    @Test("PLT-012: oversized text file representation fails with tooLarge without loading full Data")
    func whenTextFileProviderExceedsLimit_thenFailsTooLargeWithoutDataLoad() async throws {
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-plt012-\(UUID().uuidString).txt")
        try Data(repeating: 0x61, count: InboxItemReader.Budget.keyboard.maxTextBytes + 1024).write(to: tempFile)
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let provider = NSItemProvider()
        provider.registerFileRepresentation(
            forTypeIdentifier: UTType.utf8PlainText.identifier,
            fileOptions: [],
            visibility: .all
        ) { completion in
            completion(tempFile, false, nil)
            return nil
        }

        await #expect(throws: InboxError.tooLarge) {
            _ = try await InboxItemReader.item(from: [provider], budget: .keyboard)
        }
    }

    @Test("PLT-013 & CRA-010: HostURLOpener refuses non-Pesto schemes and completes safely without UIApplication")
    func whenHostURLOpenerReceivesNonPestoScheme_thenRefuses() throws {
        var results: [Bool] = []
        let badURL = try #require(URL(string: "https://example.com"))
        let refused = HostURLOpener.open(badURL, from: UIResponder()) { results.append($0) }
        #expect(!refused)
        #expect(results == [false])

        let goodURL = AppLink.url(for: .unlock)
        let noApp = HostURLOpener.open(goodURL, from: UIResponder()) { results.append($0) }
        #expect(!noApp)
        #expect(results == [false, false])
    }

    @Test("PLT-014: stopping KeyboardClipboardCapture preserves queued copies without announcing while hidden")
    func whenCaptureStopsWithQueuedSaves_thenAllCompleteSilently() async {
        let capture = KeyboardClipboardCapture()
        let firstGate = Gate()
        var deposited: [String] = []
        var announcements: [KeyboardClipboardCapture.Outcome] = []
        let depositBox = LockedStrings()

        capture.depositItem = { item in
            let text = item.text ?? ""
            if text == "first" {
                firstGate.signalEntered()
                await firstGate.waitRelease()
            }
            depositBox.append(text)
            return "\(text).file"
        }
        capture.finished = { announcements.append($0) }
        capture.start(settings: .init(mode: .off, keepsRemoteCopies: false))

        capture.save(selection: "first")
        capture.save(selection: "second")
        await firstGate.waitEntered()

        capture.stop()
        firstGate.release()
        await capture.drainPending()

        deposited = depositBox.snapshot()
        #expect(deposited == ["first", "second"])
        #expect(announcements.isEmpty)
    }

    @Test("PLT-016: Done on an empty keyboard search leaves the existing shelf filter intact")
    func whenFinishingEmptySearch_thenExistingShelfFilterStays() {
        let model = KeyboardModel()
        model.openSearch(starting: "invoice")
        model.finishSearch()
        #expect(model.shelfFilter == .words("invoice"))

        model.openSearch()
        model.finishSearch()
        #expect(model.shelfFilter == .words("invoice"))
    }

    @Test("PLT-017: Lock Screen widget VoiceOver hint reflects each configured action")
    func whenCheckingLockScreenWidgetHints_thenEachActionMatchesBehavior() {
        let copyHint = LockScreenClipsView.voiceOverHint(for: .copy)
        let openClipHint = LockScreenClipsView.voiceOverHint(for: .openClip)
        let openPestoHint = LockScreenClipsView.voiceOverHint(for: .openPesto)
        #expect(copyHint != openClipHint)
        #expect(copyHint != openPestoHint)
        #expect(openClipHint != openPestoHint)
        #expect(copyHint.lowercased().contains("cop"))
        #expect(openClipHint.lowercased().contains("clip"))
        #expect(openPestoHint.lowercased().contains("pesto"))
    }

    @Test("SEC-021: KeyboardModel transitions to locked and drops search once expiresAt passes")
    func whenKeyboardLockExpires_thenModelTransitionsToLocked() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let expiry = start.addingTimeInterval(60)
        let entry = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "Note", text: "Note", expandsOnInsert: false
        )
        let set = QuickInsertSet(createdAt: start, entries: [entry], expiresAt: expiry)

        let model = KeyboardModel()
        model.menu = KeyboardMenu(hasFullAccess: true, now: start) { set }
        model.openSearch(starting: "note")
        #expect(model.menu.state == .ready)
        #expect(!model.lockIfExpired(at: start.addingTimeInterval(30)))

        #expect(model.lockIfExpired(at: expiry))
        #expect(model.menu.state == .locked)
        #expect(!model.isSearching)
    }

    @Test("PERF-008: KeyboardViewController caches keyboard size across textDidChange calls")
    func whenTextChangesRepeatedly_thenKeyboardSizeStoreIsNotReRead() {
        let controller = KeyboardViewController()
        var reads = 0
        controller.loadSizeRecord = {
            reads += 1
            return KeyboardSizeStore.Record(size: .large, updatedAt: .now)
        }
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        let readsAfterAppear = reads
        for _ in 0..<10 {
            controller.textDidChange(nil)
        }
        #expect(reads == readsAfterAppear)
    }
}

private final class LockedStrings: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String] = []

    func append(_ value: String) {
        lock.withLock { values.append(value) }
    }

    func snapshot() -> [String] {
        lock.withLock { values }
    }
}

private struct StubAuthenticator: UserAuthenticating {
    let succeeds: Bool
    func canAuthenticate() -> Bool {
        true
    }

    func authenticate(reason _: String) async -> Bool {
        succeeds
    }
}
