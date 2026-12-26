// SPDX-License-Identifier: MIT
import Foundation
import os

/// What happens to a capture the watcher hands over: appended to the latest clip after a double ⌘C, otherwise stored as
/// a new one; a copy over the size limit is refused with its message. The app supplies the two outlets (a sound, a
/// banner), so the decision can be tested without either.
public struct CapturePipeline: Sendable {
    static let notSavedMessage = String(
        localized: "Pesto couldn\u{2019}t save what you copied. Your disk may be full."
    )
    static let keyFailedMessage = String(
        localized: "Pesto couldn\u{2019}t save what you copied. It couldn\u{2019}t use its key in your Keychain."
    )
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "Capture")

    private let storage: StorageService
    private let appendMode: AppendModeCoordinator
    private let didStore: @Sendable () async -> Void
    private let didRefuse: @Sendable (String) async -> Void

    public init(
        storage: StorageService,
        appendMode: AppendModeCoordinator,
        didStore: @escaping @Sendable () async -> Void,
        didRefuse: @escaping @Sendable (String) async -> Void
    ) {
        self.storage = storage
        self.appendMode = appendMode
        self.didStore = didStore
        self.didRefuse = didRefuse
    }

    public func handle(_ capture: PasteboardCapture) async {
        do {
            if await appendMode.shouldAppend() {
                await appendMode.reset()
                try await storage.appendToLatest(capture)
            } else {
                try await storage.ingest(capture)
            }
            await didStore()
        } catch let tooLarge as ClipSizePolicy.TooLarge {
            await didRefuse(tooLarge.message)
        } catch is CancellationError {
            // The history was cleared while this copy was being stored.
        } catch let turnedAway as MediaAdmissionError {
            Self.logger.notice("Capture not kept: \(turnedAway.localizedDescription, privacy: .public)")
            if turnedAway == .unavailable { await didRefuse(turnedAway.localizedDescription) }
        } catch {
            Self.logger.error("Ingest failed: \(error.localizedDescription, privacy: .public)")
            await didRefuse(error is BlobEncryption.Error ? Self.keyFailedMessage : Self.notSavedMessage)
        }
    }
}
