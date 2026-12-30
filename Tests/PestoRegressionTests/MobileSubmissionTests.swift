// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// What the App Store checks before it looks at the app: a privacy manifest in every iOS bundle that names the
/// required-reason APIs Pesto's code calls, and a Face ID purpose string (without it iOS ends the app the moment the
/// History Lock asks for Face ID; the simulator does not enforce it).
@Suite("The iOS app is ready to upload")
struct MobileSubmissionTests {
    static let bundleFolders = [
        "Sources/Mobile",
        "Sources/MobileShare",
        "Sources/MobileAutoFill",
        "Sources/MobileKeyboard",
        "Sources/MobileWidget",
        "Sources/MobileCoreFramework",
        "Sources/MobileExtensionCoreFramework",
        "Sources/MobileUIFramework"
    ]

    /// Every bundle the iOS app ships, with the code in its own binary: the shared Core frameworks too (ADR 0020),
    /// whose binaries are where most preferences and file-date calls live.
    static let bundleTargets = [
        "PestoMobile", "PestoShare", "PestoAutoFill", "PestoKeyboard", "PestoWidget",
        "PestoCoreFramework", "PestoExtensionCoreFramework", "PestoMobileUIFramework"
    ]

    private func targetBlock(_ name: String) throws -> Substring {
        let spec = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent("Pesto.yml"), encoding: .utf8
        )
        let start = try #require(spec.range(of: "\n  \(name):\n"), "the \(name) target")
        let rest = spec[start.upperBound...]
        return rest.range(of: "\n  [A-Za-z]+:\n", options: .regularExpression).map { rest[..<$0.lowerBound] } ?? rest
    }

    private func manifest(in folder: String) throws -> [String: Any] {
        let url = SourceTree.repositoryRoot.appendingPathComponent(folder)
            .appendingPathComponent("PrivacyInfo.xcprivacy")
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try #require(plist as? [String: Any], "\(folder)/PrivacyInfo.xcprivacy is a dictionary")
    }

    @Test("each iOS bundle says it does not track and collects nothing", arguments: bundleFolders)
    func noTrackingNoCollection(folder: String) throws {
        let plist = try manifest(in: folder)
        #expect(plist["NSPrivacyTracking"] as? Bool == false)
        #expect((plist["NSPrivacyTrackingDomains"] as? [String])?.isEmpty == true)
        #expect((plist["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true)
    }

    @Test("each iOS bundle names the reason for every required-reason API its sources call", arguments: bundleFolders)
    func requiredReasons(folder: String) throws {
        let plist = try manifest(in: folder)
        let entries = try #require(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let reasons = Dictionary(uniqueKeysWithValues: entries.compactMap { entry -> (String, [String])? in
            guard let type = entry["NSPrivacyAccessedAPIType"] as? String,
                  let reasons = entry["NSPrivacyAccessedAPITypeReasons"] as? [String] else { return nil }
            return (type, reasons)
        })
        #expect(reasons["NSPrivacyAccessedAPICategoryUserDefaults"] == ["CA92.1"])
        #expect(reasons["NSPrivacyAccessedAPICategoryFileTimestamp"]?.contains("C617.1") == true)

        let sourceSubdir = folder.replacingOccurrences(of: "Sources/", with: "")
        let scannedSubdirs: [String] = switch sourceSubdir {
        case "MobileCoreFramework": ["Core"]
        case "MobileExtensionCoreFramework": ["ExtensionCore"]
        case "MobileUIFramework": ["MobileShared"]
        default: [sourceSubdir]
        }
        let files = try scannedSubdirs.flatMap { try SourceTree.swiftFiles(in: $0, minimum: 1) }
        let combined = try files.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
        if combined.contains("UITextInputMode.activeInputModes") {
            let message = "\(folder) calls UITextInputMode.activeInputModes and must declare "
                + "NSPrivacyAccessedAPICategoryActiveKeyboards (54BD.1)"
            #expect(
                reasons["NSPrivacyAccessedAPICategoryActiveKeyboards"]?.contains("54BD.1") == true,
                Comment(rawValue: message)
            )
        }
        if combined.contains("systemUptime") {
            let message = "\(folder) calls systemUptime and must declare "
                + "NSPrivacyAccessedAPICategorySystemBootTime (35F9.1)"
            #expect(
                reasons["NSPrivacyAccessedAPICategorySystemBootTime"]?.contains("35F9.1") == true,
                Comment(rawValue: message)
            )
        }
    }

    @Test("each iOS bundle target compiles a folder that holds its privacy manifest", arguments: bundleTargets)
    func manifestInBundle(target: String) throws {
        let block = try targetBlock(target)
        let folders = Self.bundleFolders.filter { block.contains("- path: \($0)\n") }
        #expect(folders.count == 1, "\(target) lists one folder with a PrivacyInfo.xcprivacy among its sources")
    }

    @Test("the app says why it asks for Face ID")
    func faceIDPurpose() throws {
        #expect(try targetBlock("PestoMobile").contains("INFOPLIST_KEY_NSFaceIDUsageDescription:"))
    }
}
