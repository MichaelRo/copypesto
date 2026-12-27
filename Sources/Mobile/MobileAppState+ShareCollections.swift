// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore
import SwiftData

/// Where the Share Sheet's sealed collection list lives (ADR 0021, UX 24).
struct ShareCollectionsTarget {
    let file: SealedGroupFile
    let keys: SharedFileKeyStore

    static var current: ShareCollectionsTarget? {
        guard LaunchMode.current == .normal,
              let file = SealedGroupFile.current(.shareCollections) else { return nil }
        let secrets = SharedKeychainSecretStore(accessGroup: AppIdentity.shareKeychainGroup(in: .main))
        return ShareCollectionsTarget(
            file: file,
            keys: SharedFileKeyStore(secrets: secrets, account: AppIdentity.shareKeyAccount)
        )
    }
}

/// Keeps the sealed list of unlocked manual collections for the iOS Share Sheet (ADR 0021, UX 24).
/// Written only while unlocked; holds collection names, symbols, and IDs — never any clip content or locked
/// collections. Removed immediately on History Lock, Clear History, or Clear Everything.
extension MobileAppState {
    private nonisolated static let shareCollectionsLogger = Logger(
        subsystem: AppIdentity.logSubsystem,
        category: "ShareCollections"
    )

    private var activeShareCollectionsTarget: ShareCollectionsTarget? {
        shareCollectionsOverride ?? ShareCollectionsTarget.current
    }

    func startShareCollections(container: ModelContainer) {
        shareCollectionsObserver = ModelSaveObserver.observeChanges(in: container) { [weak self] change in
            if let change, !change.touchesPinboard { return }
            self?.writeShareCollections()
        }
        writeShareCollections()
    }

    @discardableResult
    func writeShareCollections() -> Task<Void, Never>? {
        let previous = shareCollectionsWrite
        previous?.cancel()
        shareCollectionsGeneration &+= 1
        let expectedGeneration = shareCollectionsGeneration
        guard keyRecoveryState == nil, !isHistoryLockedNow(), let container = historyContainer,
              let target = activeShareCollectionsTarget else
        {
            removeShareCollections(waitingOn: previous)
            return nil
        }
        let locked = LockedCollections.current()
        let task = Task { [weak self] in
            await previous?.value
            do {
                guard !Task.isCancelled, let self,
                      self.shareCollectionsGeneration == expectedGeneration,
                      self.keyRecoveryState == nil,
                      !self.isHistoryLockedNow() else { return }
                let snapshot = try await Self.buildShareCollectionsOffMain(container: container, lockedIDs: locked)
                guard !Task.isCancelled,
                      self.shareCollectionsGeneration == expectedGeneration,
                      self.keyRecoveryState == nil,
                      !self.isHistoryLockedNow() else { return }
                try await Self.writeShareCollectionsOffMain(snapshot: snapshot, target: target)
                if self.shareCollectionsGeneration != expectedGeneration
                    || self.keyRecoveryState != nil
                    || self.isHistoryLockedNow(),
                    self.shareCollectionsWrite == nil
                {
                    target.file.remove()
                }
            } catch is CancellationError {
                return
            } catch {
                Self.shareCollectionsLogger.error(
                    "Share collections snapshot not written: \(error.localizedDescription, privacy: .public)"
                )
                if let self, self.shareCollectionsGeneration == expectedGeneration {
                    target.file.remove()
                }
            }
        }
        shareCollectionsWrite = task
        return task
    }

    func removeShareCollections() {
        let inFlight = shareCollectionsWrite
        inFlight?.cancel()
        shareCollectionsWrite = nil
        shareCollectionsGeneration &+= 1
        removeShareCollections(waitingOn: inFlight)
    }

    private func removeShareCollections(waitingOn inFlight: Task<Void, Never>?) {
        guard let target = activeShareCollectionsTarget else { return }
        target.file.remove()
        guard let inFlight else { return }
        let expected = shareCollectionsGeneration
        shareCollectionsWrite = Task { [weak self] in
            await inFlight.value
            guard let self, self.shareCollectionsGeneration == expected else { return }
            target.file.remove()
        }
    }

    /// Waits until any in-flight share-collections writes have finished.
    func shareCollectionsSettled() async {
        var last: Task<Void, Never>?
        while let latest = shareCollectionsWrite, latest != last {
            await latest.value
            last = latest
        }
    }

    @concurrent
    private static func buildShareCollectionsOffMain(
        container: ModelContainer,
        lockedIDs: Set<UUID>
    ) async throws
    -> ShareCollectionsSnapshot {
        try ShareCollectionsSnapshot.build(in: ModelContext(container), lockedIDs: lockedIDs)
    }

    @concurrent
    private static func writeShareCollectionsOffMain(
        snapshot: ShareCollectionsSnapshot,
        target: ShareCollectionsTarget
    ) async throws {
        try Task.checkCancellation()
        if snapshot.entries.isEmpty {
            target.file.remove()
            return
        }
        let key = try target.keys.loadOrCreate()
        try Task.checkCancellation()
        try target.file.write(snapshot, with: key)
    }
}
