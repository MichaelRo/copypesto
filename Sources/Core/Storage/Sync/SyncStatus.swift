// SPDX-License-Identifier: MIT
import Foundation
import os

private let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "SyncHighWater")

/// What Settings says about sync: always a real state, never "connected" by default.
public enum SyncStatus: Equatable, Sendable {
    case off
    case paused
    case upToDate(Date)
    case receiving(done: Int, total: Int)
    case waitingForFolder
    case folderMissing
    case nothingNew(since: Date)
    case needsKey
    /// The keys are on this device, and the system wants the person before it hands them over.
    case keyClosed
    case storageFull(isICloud: Bool)
    case refused(String)
}

public enum SyncHighWaterLoad: Equatable, Sendable {
    case loaded(SyncHighWater)
    /// The marks file exists on disk but could not be opened right now (e.g. locked Keychain); sync waits rather than
    /// overwriting it with empty marks.
    case unavailable
    /// The marks file exists on disk but failed authentication or decoding; sync refuses to run without user repair so
    /// the epoch floor and peer key pins are never silently discarded.
    case corrupt
}

/// Where the marks of how far each other Mac's log has been applied are kept: sealed in this Mac's own store.
public protocol SyncHighWaterStoring: Sendable {
    func load() -> SyncHighWater
    func loadChecked() -> SyncHighWaterLoad
    func save(_ water: SyncHighWater)
}

public extension SyncHighWaterStoring {
    func loadChecked() -> SyncHighWaterLoad {
        .loaded(load())
    }
}

public struct SealedHighWaterStore: SyncHighWaterStoring {
    public static var standardURL: URL {
        AppPaths.supportDirectory.appendingPathComponent("sync-highwater.sealed")
    }

    private let file: SealedFile

    public init(url: URL, encryption: BlobEncryption = BlobEncryption()) {
        file = SealedFile(url: url, encryption: encryption)
    }

    public func loadChecked() -> SyncHighWaterLoad {
        switch file.readResult(removeIfCorrupt: false) {
        case .missing:
            return .loaded(SyncHighWater())
        case let .ok(data):
            guard let decoded = try? JSONDecoder().decode(SyncHighWater.self, from: data) else {
                return .corrupt
            }
            return .loaded(decoded)
        case .unavailable:
            return .unavailable
        case .corrupt:
            return .corrupt
        }
    }

    public func load() -> SyncHighWater {
        if case let .loaded(water) = loadChecked() { return water }
        return SyncHighWater()
    }

    public func save(_ water: SyncHighWater) {
        guard let data = try? JSONEncoder().encode(water) else { return }
        do {
            try file.write(data)
        } catch {
            logger.error("Could not save the sync marks: \(error.localizedDescription, privacy: .public)")
        }
    }
}
