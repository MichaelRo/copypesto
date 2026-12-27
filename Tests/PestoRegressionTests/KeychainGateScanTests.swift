// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// While Pesto holds macOS's Keychain questions, one call on a locked login keychain, even for an item that is not
/// there, makes macOS refuse its unlock dialog to the process from then on. `KeychainQuestions` is the one place that
/// knows not to make it.
@Suite("Calls on the login keychain")
struct KeychainGateScanTests {
    /// These name the data protection keychain, which has no lock dialog.
    private static let dataProtection: Set = ["SharedKeychainSecretStore.swift", "SyncKeychain.swift"]

    @Test("only KeychainQuestions calls SecItem functions on the login keychain")
    func whenCoreAndAppAreScanned_thenEveryCallGoesThroughTheGate() throws {
        let call = try NSRegularExpression(pattern: #"SecItem(CopyMatching|Add|Update|Delete)\("#)
        var offenders: [String] = []
        for (folder, minimum) in [("Core", 200), ("App", 30), ("Features", 60)] {
            for file in try SourceTree.swiftFiles(in: folder, minimum: minimum)
                where file.lastPathComponent != "KeychainQuestions.swift"
                && !Self.dataProtection.contains(file.lastPathComponent)
            {
                let text = try String(contentsOf: file, encoding: .utf8)
                if call.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
                    offenders.append(file.lastPathComponent)
                }
            }
        }
        #expect(offenders.isEmpty, "Use KeychainQuestions: \(offenders)")
    }
}
