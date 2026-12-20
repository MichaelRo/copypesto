// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// PestoCore is linked into every app extension (ADR 0020–0023), and `MobileShared` is compiled into the app,
/// AutoFill and the keyboard. No extension or shared extension layer may open the store, touch the history/sync/backup
/// keys, or reach the network.
@Suite("Extensions reach no history key, no store and no network")
struct WidgetExtensionReachTests {
    private static let forbidden = [
        #"\bBlobEncryption\b"#, #"\bKeychainSecretStore\b"#, #"\bloadOrCreateKey\b"#, #"\bblobKeyAccount\b"#,
        #"\binboxKeyAccount\b"#, #"\bInboxKeyStore\b"#, #"\bBackupKeyStore\b"#, #"\bSyncKeyStore\b"#,
        #"\bKeychainDeviceKeyStore\b"#, #"\bAppKeychainGroup\b"#,
        #"\bModelContainer\b"#, #"\bModelContext\b"#, #"\bStorageService\b"#, #"\bModelContainerSetup\b"#,
        #"\bHistoryExporter\b"#,
        #"\bURLMetadataFetcher\b"#, #"\bLinkPreviewLoader\b"#, #"\bRemoteGIFFetcher\b"#, #"\bURLSession\b"#,
        #"\bLPMetadataProvider\b"#, #"\bNWConnection\b"#, #"\bSyncController\b"#
    ]

    private static let scannedFolders: [(folder: String, minimum: Int)] = [
        ("Widget", 10),
        ("Controls", 1),
        ("MobileWidget", 2),
        ("MobileKeyboard", 4),
        ("MobileShare", 3),
        ("MobileAutoFill", 2),
        ("MobileShared", 1)
    ]

    @Test("every extension folder and MobileShared name none of the forbidden store, key, or network types")
    func extensionsReachOnlyTheirSnapshot() throws {
        let files = try Self.scannedFolders.flatMap { try SourceTree.swiftFiles(in: $0.folder, minimum: $0.minimum) }
        var offenders: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for pattern in Self.forbidden where text.range(of: pattern, options: .regularExpression) != nil {
                offenders.append("\(SourceTree.relativePath(file)) names \(pattern)")
            }
        }
        #expect(offenders.isEmpty, "\(offenders.joined(separator: "\n"))")
    }

    @Test("the scan sees a name it forbids")
    func patternsMatch() {
        let sample = "let key = try BlobEncryption().loadOrCreateKey(); URLSession.shared"
        let hits = Self.forbidden.filter { sample.range(of: $0, options: .regularExpression) != nil }
        #expect(hits.count == 3)
        #expect(
            "SharedKeychainSecretStore(accessGroup: g)".range(of: Self.forbidden[1], options: .regularExpression)
                == nil,
            "the widget's own Keychain group store is allowed"
        )
    }
}
