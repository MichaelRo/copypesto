// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import PestoCore
import SwiftData

struct PeerCommand: Decodable {
    let op: String
    var key: String?
    var text: String?
    var title: String?
    var collection: String?
    var copiedAt: Double?
    var pastedAt: Double?
    var path: String?
    var relativePath: String?
}

struct CloudFileStatus: Encodable {
    let relativePath: String
    let isUbiquitous: Bool
    let isUploaded: Bool
    let downloadingStatus: String
    let isDataless: Bool
    let sizeBytes: Int64
}

struct PeerResponse: Encodable {
    var ok = true
    var error: String?
    var status: String?
    var flow: String?
    var isEnabled: Bool?
    var recoveryKey: String?
    var words: [String]?
    var pendingJoinWords: [String]?
    var clips: [String]?
    var hidden: [String]?
    var collectionOrder: [String]?
    var restored: Int?
    var removedByTombstone: Int?
    var folderIsUbiquitous: Bool?
    var files: [CloudFileStatus]?
    var fileCount: Int?
    var allUploaded: Bool?
    var anyDataless: Bool?
    var evictedCount: Int?
    var evictErrors: [String]?
}

private struct FileSecretStore: SecretStoring {
    let directory: URL

    private func fileURL(service: String, account: String) -> URL {
        let name = Data("\(service)|\(account)".utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
        return directory.appendingPathComponent(name)
    }

    func read(service: String, account: String) throws -> Data? {
        let url = fileURL(service: service, account: account)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    func write(_ data: Data, service: String, account: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL(service: service, account: account), options: .atomic)
    }

    func delete(service: String, account: String) {
        try? FileManager.default.removeItem(at: fileURL(service: service, account: account))
    }
}

private func parseArg(_ flag: String, in args: [String]) -> String? {
    guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
    return args[idx + 1]
}

private func describeStatus(_ status: SyncStatus) -> String {
    switch status {
    case .off: "off"
    case .paused: "paused"
    case .upToDate: "upToDate"
    case .receiving: "receiving"
    case .waitingForFolder: "waitingForFolder"
    case .folderMissing: "folderMissing"
    case .nothingNew: "nothingNew"
    case .needsKey: "needsKey"
    case .keyClosed: "keyClosed"
    case let .storageFull(isICloud): "storageFull:\(isICloud ? "icloud" : "folder")"
    case let .refused(reason): "refused:\(reason)"
    }
}

private func describeFlow(_ flow: SyncFlow) -> String {
    switch flow {
    case .idle: "idle"
    case .setUp: "setUp"
    case .joinOffer: "joinOffer"
    case .iCloudKeychainOff: "iCloudKeychainOff"
    case .needsKey: "needsKey"
    case .chooseApprover: "chooseApprover"
    case .pairing: "pairing"
    case .enterRecoveryKey: "enterRecoveryKey"
    case .recoveryKey: "recoveryKey"
    case let .failed(reason): "failed:\(reason)"
    case .showingCode, .codeExpired, .codeScannedTwice, .waitingForPeer, .waitingForApproval, .allowScanned:
        "pairingCode:\(flow)"
    }
}

@MainActor
final class PeerHost {
    let container: ModelContainer
    let storage: StorageService
    let controller: SyncController
    let deviceID: String
    let storeDir: URL
    let syncDir: URL

    @MainActor
    init(storeDir: URL, syncDir: URL, deviceID: String, deviceName: String) throws {
        self.storeDir = storeDir
        self.syncDir = syncDir
        self.deviceID = deviceID
        try FileManager.default.createDirectory(at: storeDir, withIntermediateDirectories: true)
        let storeURL = storeDir.appendingPathComponent("clips.store")
        container = try ModelContainerSetup.openClips(storeURL: storeURL)

        let encryption = BlobEncryption()
        _ = try encryption.loadOrCreateKey()
        let env = StorageEnvironment.testing {
            $0.sequenceCounter = SequenceCounter(defaults: AppDefaults.store)
            $0.deviceID = { deviceID }
            $0.keyRotator = { try encryption.rotateKey() }
            $0.previewSealer = { data, aad in try encryption.encrypt(data, associatedData: aad) }
        }
        storage = StorageService(modelContainer: container, environment: env)

        let secrets = FileSecretStore(directory: storeDir.appendingPathComponent("secrets", isDirectory: true))
        let highWater = SealedHighWaterStore(url: storeDir.appendingPathComponent("highwater.sealed"))
        var syncEnv = SyncController.Environment(
            container: container,
            storage: storage,
            folder: syncDir,
            keyStore: ThisDeviceSyncKeyStore(secrets: secrets),
            deviceKeys: KeychainDeviceKeyStore(secrets: secrets),
            highWater: highWater,
            defaults: AppDefaults.store,
            deviceID: deviceID,
            deviceName: deviceName
        )
        syncEnv.timing.batchWindow = Duration.milliseconds(50)
        syncEnv.timing.pollInterval = Duration.seconds(30)
        controller = SyncController(syncEnv)
    }

    @MainActor
    func handle(_ cmd: PeerCommand) async -> PeerResponse {
        do {
            if let syncResp = try await handleSyncOp(cmd) { return syncResp }
            if let pairResp = try await handlePairingOp(cmd) { return pairResp }
            if let clipResp = try await handleClipOp(cmd) { return clipResp }
            if let backupResp = try await handleBackupOp(cmd) { return backupResp }
            if let secretResp = try await handleSecretOp(cmd) { return secretResp }
            if let cloudResp = try handleCloudOp(cmd) { return cloudResp }
            return PeerResponse(ok: false, error: "unknown op \(cmd.op)")
        } catch {
            return PeerResponse(ok: false, error: error.localizedDescription)
        }
    }

    @MainActor
    private func handleSyncOp(_ cmd: PeerCommand) async throws -> PeerResponse? {
        switch cmd.op {
        case "turnOn":
            await controller.turnOn()
            return baseResponse()
        case "resumeIfEnabled":
            controller.resumeIfEnabled()
            return baseResponse()
        case "syncNow":
            await controller.syncNow()
            return baseResponse()
        case "pause":
            controller.pause()
            return baseResponse()
        case "reset":
            await controller.reset()
            return baseResponse()
        case "leave":
            controller.leave()
            return baseResponse()
        case "quit":
            return baseResponse()
        default:
            return nil
        }
    }

    @MainActor
    private func handlePairingOp(_ cmd: PeerCommand) async throws -> PeerResponse? {
        switch cmd.op {
        case "askAnotherMac":
            controller.askAnotherMac()
            return baseResponse()
        case "refresh":
            controller.refresh()
            var resp = baseResponse()
            resp.pendingJoinWords = controller.pendingJoin?.words
            return resp
        case "allowPending":
            guard let pending = controller.pendingJoin else {
                return PeerResponse(ok: false, error: "no pending join")
            }
            controller.allow(pending)
            return baseResponse()
        case "confirmJoin":
            controller.confirmJoin()
            return baseResponse()
        case "useRecoveryKey":
            await controller.useRecoveryKey(cmd.key ?? "")
            return baseResponse()
        default:
            return nil
        }
    }

    @MainActor
    private func handleClipOp(_ cmd: PeerCommand) async throws -> PeerResponse? {
        switch cmd.op {
        case "copy":
            let text = cmd.text ?? ""
            let payload = Data(text.utf8)
            let hash = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
            let timestamp = cmd.copiedAt.map { Date(timeIntervalSince1970: $0) } ?? .now
            try await storage.ingest(PasteboardCapture(
                typeIdentifier: "public.utf8-plain-text", payload: payload, payloadString: text,
                frontmostBundleID: "com.apple.Notes", timestamp: timestamp, contentHash: hash
            ))
            if let title = cmd.title, let item = try findItem(text: text) {
                item.customTitle = title
                try ModelContext(container).saveOrRollback()
            }
            if let colName = cmd.collection {
                try assignCollection(name: colName, toText: text, copiedAt: cmd.copiedAt)
            }
            return baseResponse()
        case "editTitle":
            guard let item = try findItem(text: cmd.text) else {
                return PeerResponse(ok: false, error: "clip not found")
            }
            item.customTitle = cmd.title
            try ModelContext(container).saveOrRollback()
            return baseResponse()
        case "delete":
            guard let item = try findItem(text: cmd.text) else {
                return PeerResponse(ok: false, error: "clip not found")
            }
            try await storage.deleteItems(ids: [item.id], reason: .user)
            return baseResponse()
        case "notePasted":
            guard let item = try findItem(text: cmd.text) else {
                return PeerResponse(ok: false, error: "clip not found")
            }
            let date = cmd.pastedAt.map { Date(timeIntervalSince1970: $0) } ?? .now
            _ = try await storage.notePasted(id: item.id, at: date)
            return baseResponse()
        default:
            return nil
        }
    }

    @MainActor
    private func handleSecretOp(_ cmd: PeerCommand) async throws -> PeerResponse? {
        switch cmd.op {
        case "treatAsSecret":
            guard let item = try findItem(text: cmd.text) else {
                return PeerResponse(ok: false, error: "clip not found")
            }
            _ = try await storage.treatAsSecret(id: item.id)
            return baseResponse()
        case "includeSecrets":
            await controller.setIncludesSecrets(true)
            return baseResponse()
        default:
            return nil
        }
    }

    @MainActor
    private func handleCloudOp(_ cmd: PeerCommand) throws -> PeerResponse? {
        switch cmd.op {
        case "cloudStatus":
            try cloudStatusResponse()
        case "evict":
            try evictResponse(relativePath: cmd.relativePath)
        default:
            nil
        }
    }

    private func isDatalessFile(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return false }
        return (info.st_flags & 0x4000_0000) != 0
    }

    private func describeDownloadingStatus(_ status: URLUbiquitousItemDownloadingStatus?) -> String {
        switch status {
        case .current: "current"
        case .downloaded: "downloaded"
        case .notDownloaded: "notDownloaded"
        default: "none"
        }
    }

    private func enumeratedSyncFiles() -> [(url: URL, relativePath: String)] {
        let rootResolved = syncDir.resolvingSymlinksInPath().standardizedFileURL
        let rootPrefix = rootResolved.path.hasSuffix("/") ? rootResolved.path : rootResolved.path + "/"
        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .isUbiquitousItemKey,
            .ubiquitousItemIsUploadedKey,
            .ubiquitousItemDownloadingStatusKey
        ]
        guard let enumerator = FileManager.default.enumerator(
            at: rootResolved,
            includingPropertiesForKeys: keys,
            options: []
        ) else { return [] }

        var results: [(url: URL, relativePath: String)] = []
        for case let fileURL as URL in enumerator {
            let name = fileURL.lastPathComponent
            if name == ".DS_Store" || name == ".Spotlight-V100" || name == ".fseventsd" {
                continue
            }
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  values.isSymbolicLink != true,
                  values.isRegularFile == true else { continue }
            let resolvedPath = fileURL.resolvingSymlinksInPath().standardizedFileURL.path
            guard resolvedPath.hasPrefix(rootPrefix) else { continue }
            let rel = String(resolvedPath.dropFirst(rootPrefix.count))
            results.append((fileURL, rel))
        }
        return results.sorted { $0.relativePath < $1.relativePath }
    }

    @MainActor
    private func cloudStatusResponse() throws -> PeerResponse {
        var resp = baseResponse()
        var freshSyncDir = URL(fileURLWithPath: syncDir.path, isDirectory: true)
        freshSyncDir.removeAllCachedResourceValues()
        let folderVals = try? freshSyncDir.resourceValues(forKeys: [.isUbiquitousItemKey])
        resp.folderIsUbiquitous = folderVals?.isUbiquitousItem == true

        let keys: Set<URLResourceKey> = [
            .fileSizeKey,
            .isUbiquitousItemKey,
            .ubiquitousItemIsUploadedKey,
            .ubiquitousItemDownloadingStatusKey
        ]
        var fileStatuses: [CloudFileStatus] = []
        for entry in enumeratedSyncFiles() {
            let vals = try? entry.url.resourceValues(forKeys: keys)
            let isUbiquitous = vals?.isUbiquitousItem == true
            let isUploaded = vals?.ubiquitousItemIsUploaded == true
            let statusStr = describeDownloadingStatus(vals?.ubiquitousItemDownloadingStatus)
            let dataless = isDatalessFile(entry.url)
            let size = Int64(vals?.fileSize ?? 0)
            fileStatuses.append(CloudFileStatus(
                relativePath: entry.relativePath,
                isUbiquitous: isUbiquitous,
                isUploaded: isUploaded,
                downloadingStatus: statusStr,
                isDataless: dataless,
                sizeBytes: size
            ))
        }
        resp.files = fileStatuses
        resp.fileCount = fileStatuses.count
        resp.allUploaded = !fileStatuses.isEmpty && fileStatuses.allSatisfy { $0.isUbiquitous && $0.isUploaded }
        resp.anyDataless = fileStatuses.contains {
            $0.isDataless || $0.downloadingStatus == "notDownloaded" || $0.relativePath.hasSuffix(".icloud")
        }
        return resp
    }

    @MainActor
    private func evictResponse(relativePath: String?) throws -> PeerResponse {
        let rootResolved = syncDir.resolvingSymlinksInPath().standardizedFileURL
        let rootPrefix = rootResolved.path.hasSuffix("/") ? rootResolved.path : rootResolved.path + "/"

        let targets: [(url: URL, relativePath: String)]
        if let relativePath {
            let candidate = rootResolved.appendingPathComponent(relativePath).standardizedFileURL
            let resolved = candidate.resolvingSymlinksInPath().standardizedFileURL
            guard resolved.path.hasPrefix(rootPrefix) else {
                return PeerResponse(ok: false, error: "relativePath escapes syncDir")
            }
            var info = stat()
            guard lstat(candidate.path, &info) == 0 else {
                return PeerResponse(ok: false, error: "relativePath does not exist")
            }
            let fileType = info.st_mode & S_IFMT
            guard fileType == S_IFREG else {
                return PeerResponse(
                    ok: false,
                    error: "relativePath must be a regular file (not a symlink or directory)"
                )
            }
            targets = [(resolved, relativePath)]
        } else {
            targets = enumeratedSyncFiles()
        }

        var evicted = 0
        var errors: [String] = []
        for entry in targets {
            do {
                try FileManager.default.evictUbiquitousItem(at: entry.url)
                evicted += 1
            } catch {
                errors.append("\(entry.relativePath): \(error.localizedDescription)")
            }
        }
        var resp = baseResponse()
        resp.evictedCount = evicted
        resp.evictErrors = errors
        return resp
    }

    @MainActor
    private func handleBackupOp(_ cmd: PeerCommand) async throws -> PeerResponse? {
        switch cmd.op {
        case "exportBackup":
            guard let path = cmd.path else { return PeerResponse(ok: false, error: "missing path") }
            let (records, _) = try await storage.backupRecords(includeSensitive: false)
            let data = try BackupFile.write(
                records: records,
                origin: BackupOrigin(sequence: 1, deviceID: deviceID, createdAt: .now),
                key: BackupKey(symmetricKey: SymmetricKey(size: .bits256)),
                passphrase: "peer-test-passphrase",
                iterations: 1000
            )
            try data.write(to: URL(fileURLWithPath: path))
            return baseResponse()
        case "restoreBackup":
            guard let path = cmd.path else { return PeerResponse(ok: false, error: "missing path") }
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            let contents = try BackupFile.read(
                data, credential: BackupCredential.passphrase("peer-test-passphrase")
            )
            let summary = try await storage.restore(contents)
            var resp = baseResponse()
            resp.restored = summary.restored
            resp.removedByTombstone = summary.removedByTombstone
            return resp
        case "state":
            return try stateResponse(collection: cmd.collection)
        default:
            return nil
        }
    }

    @MainActor
    private func findItem(text: String?) throws -> ClipboardItem? {
        try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
            .first(where: { $0.blob?.decryptedText() == text })
    }

    @MainActor
    private func stateResponse(collection: String?) throws -> PeerResponse {
        var resp = baseResponse()
        let context = ModelContext(container)
        let items = try context.fetch(
            FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        )
        resp.clips = items.compactMap { $0.blob?.decryptedText() }
        resp.hidden = items.filter { $0.sensitivityRaw != nil }.compactMap { $0.blob?.decryptedText() }
        if let colName = collection,
           let board = try context.fetch(FetchDescriptor<Pinboard>()).first(where: { $0.name == colName })
        {
            let inBoard = items.filter { $0.collectionID == board.id }
            resp.collectionOrder = CollectionOrder.sorted(inBoard).compactMap {
                $0.blob?.decryptedText()
            }
        }
        return resp
    }

    @MainActor
    private func assignCollection(name: String, toText text: String, copiedAt: Double?) throws {
        let context = ModelContext(container)
        let board: Pinboard
        if let existing = try context.fetch(FetchDescriptor<Pinboard>()).first(where: { $0.name == name }) {
            board = existing
        } else {
            let created = Pinboard(name: name, symbolName: "folder", colorHex: "#34C759", sortOrder: 0)
            context.insert(created)
            try context.saveOrRollback()
            board = created
        }
        guard let item = try context.fetch(FetchDescriptor<ClipboardItem>())
            .first(where: { $0.blob?.decryptedText() == text }) else { return }
        item.collectionID = board.id
        item.isPinned = true
        if let copiedAt {
            item.adoptFirstCopy(Date(timeIntervalSince1970: copiedAt))
        }
        try context.saveOrRollback()
    }

    @MainActor
    private func baseResponse() -> PeerResponse {
        var resp = PeerResponse()
        resp.status = describeStatus(controller.status)
        resp.flow = describeFlow(controller.flow)
        resp.isEnabled = controller.isEnabled
        if case let .recoveryKey(key) = controller.flow {
            resp.recoveryKey = key
        }
        if case let .pairing(words, _) = controller.flow {
            resp.words = words
        }
        resp.pendingJoinWords = controller.pendingJoin?.words
        return resp
    }
}

guard LaunchMode.current == .hostedTests,
      let session = ProcessInfo.processInfo.environment["XCTestSessionIdentifier"], !session.isEmpty else
{
    fputs("SyncPeerTool requires an isolated XCTest session.\n", stderr)
    exit(77)
}

let args = CommandLine.arguments
guard let storePath = parseArg("--store-dir", in: args),
      let syncPath = parseArg("--sync-dir", in: args),
      let deviceID = parseArg("--device-id", in: args),
      let deviceName = parseArg("--device-name", in: args) else
{
    fputs(
        "Usage: SyncPeerTool -UITestMode --store-dir <dir> --sync-dir <dir> --device-id <id> --device-name <name>\n",
        stderr
    )
    exit(2)
}

let host = try await MainActor.run {
    try PeerHost(
        storeDir: URL(fileURLWithPath: storePath, isDirectory: true),
        syncDir: URL(fileURLWithPath: syncPath, isDirectory: true),
        deviceID: deviceID,
        deviceName: deviceName
    )
}

let decoder = JSONDecoder()
let encoder = JSONEncoder()

while let line = await Task.detached(operation: { readLine(strippingNewline: true) }).value {
    if line.isEmpty { continue }
    let data = Data(line.utf8)
    let response: PeerResponse
    do {
        let cmd = try decoder.decode(PeerCommand.self, from: data)
        response = await host.handle(cmd)
        let out = try encoder.encode(response)
        FileHandle.standardOutput.write(out + Data("\n".utf8))
        fflush(stdout)
        if cmd.op == "quit" {
            exit(0)
        }
    } catch {
        let errResp = PeerResponse(ok: false, error: error.localizedDescription)
        if let out = try? encoder.encode(errResp) {
            FileHandle.standardOutput.write(out + Data("\n".utf8))
            fflush(stdout)
        }
    }
}
