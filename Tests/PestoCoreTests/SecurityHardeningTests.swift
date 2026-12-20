// SPDX-License-Identifier: MIT
import CryptoKit
import Darwin
import Foundation
import SwiftData
import Testing
@testable import PestoCore
@testable import PestoCoreNetworking

@Suite("Security Hardening Regressions")
struct SecurityHardeningTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("UnclutterLibraryReader rejects absolute paths, parent traversal, and symlinks")
    func whenUnclutterEntryEscapesBaseDir_thenItIsSkipped() async throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let unclutterDir = root.appendingPathComponent("unclutter", isDirectory: true)
        try FileManager.default.createDirectory(at: unclutterDir, withIntermediateDirectories: true)

        let outsideFile = root.appendingPathComponent("secret.txt")
        try Data("TOP_SECRET".utf8).write(to: outsideFile)

        let symlinkFile = unclutterDir.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(at: symlinkFile, withDestinationURL: outsideFile)

        let historyPlist: [String: Any] = [
            "0": ["content": outsideFile.path, "type": 0, "timestamp": Date()],
            "1": ["content": "../secret.txt", "type": 0, "timestamp": Date()],
            "2": ["content": "link.txt", "type": 0, "timestamp": Date()]
        ]
        let plistURL = unclutterDir.appendingPathComponent("history.plist")
        let plistData = try PropertyListSerialization.data(fromPropertyList: historyPlist, format: .xml, options: 0)
        try plistData.write(to: plistURL)

        let library = try await UnclutterLibraryReader.read(databaseAt: plistURL)
        #expect(library.records.isEmpty)
        #expect(library.skipped == 3)
    }

    @Test("HistoryExporter excludes secrets from plaintext JSON export")
    func whenExportingHistoryJSON_thenSecretsAreExcluded() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let normal = ClipboardItem(
            type: .text, previewText: "hello world", contentHash: "h1", byteSize: 11, deviceID: "d", sequenceNumber: 1
        )
        let secret = ClipboardItem(
            type: .text, previewText: "sk-live-secret-1234", sensitivity: .apiKey,
            contentHash: "h2", byteSize: 19, deviceID: "d", sequenceNumber: 2
        )
        context.insert(normal)
        context.insert(secret)
        try context.save()

        let data = try await HistoryExporter(modelContainer: container).export(lockedCollections: [])
        let json = String(data: data, encoding: .utf8) ?? ""
        #expect(json.contains("hello world"))
        #expect(!json.contains("sk-live-secret-1234"))
    }

    @Test("LinkPreviewEligibility rejects private, loopback, link-local, ULA, and IPv4-mapped IPv6 addresses")
    func whenIPAddressIsPrivate_thenRejected() {
        #expect(LinkPreviewEligibility.isPrivateIPv4Address("127.0.0.1"))
        #expect(LinkPreviewEligibility.isPrivateIPv4Address("10.0.0.1"))
        #expect(LinkPreviewEligibility.isPrivateIPv4Address("172.16.0.1"))
        #expect(LinkPreviewEligibility.isPrivateIPv4Address("192.168.1.1"))
        #expect(LinkPreviewEligibility.isPrivateIPv4Address("169.254.169.254"))
        #expect(LinkPreviewEligibility.isPrivateIPv4Address("100.64.0.1"))
        #expect(LinkPreviewEligibility.isPrivateIPv4Address("0.0.0.0"))
        #expect(!LinkPreviewEligibility.isPrivateIPv4Address("93.184.216.34"))

        #expect(LinkPreviewEligibility.isPrivateIPv6Address("::1"))
        #expect(LinkPreviewEligibility.isPrivateIPv6Address("::"))
        #expect(LinkPreviewEligibility.isPrivateIPv6Address("fe80::1"))
        #expect(LinkPreviewEligibility.isPrivateIPv6Address("fc00::1"))
        #expect(LinkPreviewEligibility.isPrivateIPv6Address("fd12:3456::1"))
        #expect(LinkPreviewEligibility.isPrivateIPv6Address("::ffff:127.0.0.1"))
        #expect(LinkPreviewEligibility.isPrivateIPv6Address("::ffff:169.254.169.254"))
        #expect(!LinkPreviewEligibility.isPrivateIPv6Address("2606:2800:220:1:248:1893:25c8:1946"))
    }

    @Test("URLMetadataFetcher uses ephemeral session configuration without cache or cookies")
    func whenMakingSessionConfiguration_thenItIsEphemeralWithNoCacheOrCookies() {
        let config = URLMetadataFetcher.ephemeralConfiguration(from: .default)
        #expect(config.urlCache == nil)
        #expect(config.httpCookieStorage == nil)
        #expect(config.urlCredentialStorage == nil)
        #expect(!config.httpShouldSetCookies)
        #expect(config.requestCachePolicy == URLRequest.CachePolicy.reloadIgnoringLocalAndRemoteCacheData)
    }

    @Test("SyncFolderService validates 64-hex blob names and bounded regular-file reads")
    func whenBlobNameOrSyncFileIsUnsafe_thenRejected() throws {
        #expect(!SyncFolderService.isValidBlobName("../evil"))
        #expect(!SyncFolderService.isValidBlobName("not-hex"))
        #expect(SyncFolderService.isValidBlobName(String(repeating: "a", count: 64)))

        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("big.pestolog")
        try Data(repeating: 0x41, count: 128).write(to: target)
        let link = root.appendingPathComponent("link.pestolog")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        #expect(SyncFolderService.readBoundedRegularFile(at: link, maxBytes: 1024) == nil)
        #expect(SyncFolderService.readBoundedRegularFile(at: target, maxBytes: 64) == nil)
        #expect(SyncFolderService.readBoundedRegularFile(at: target, maxBytes: 128)?.count == 128)
    }

    @Test("PasteLibraryReader validates join table names strictly")
    func whenJoinTableNameIsMalformed_thenRejected() {
        #expect(PasteLibraryReader.isValidJoinTableName("Z_12LISTS"))
        #expect(!PasteLibraryReader.isValidJoinTableName("Z_12LISTS; DROP TABLE ZSNIPPET--"))
        #expect(!PasteLibraryReader.isValidJoinTableName("Z_LISTS"))
    }
}
