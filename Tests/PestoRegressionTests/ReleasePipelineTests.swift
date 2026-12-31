// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// `make release` once ran its team id through a placeholder that `envsubst` never replaced, and Sparkle
/// (the code that installs updates) was pinned by a tag that can move.
@Suite("Release pipeline")
struct ReleasePipelineTests {
    private func text(_ relative: String) throws -> String {
        try String(contentsOf: SourceTree.repositoryRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    private func renderExportOptions(team: String, profiles: [String] = []) throws -> (code: Int32, output: String) {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: out) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [
            SourceTree.repositoryRoot.appendingPathComponent("scripts/render-export-options.sh").path, team, out.path
        ] + profiles
        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let rendered = (try? String(contentsOf: out, encoding: .utf8)) ?? ""
        return (process.terminationStatus, rendered + (String(bytes: data, encoding: .utf8) ?? ""))
    }

    @Test("the export options carry the team id, with no placeholder left")
    func exportOptionsAreRendered() throws {
        let result = try renderExportOptions(team: "ABCDE12345")
        #expect(result.code == 0, "\(result.output)")
        #expect(result.output.contains("<string>ABCDE12345</string>"))
        #expect(!result.output.contains("$("), "a placeholder survived")
        #expect(!result.output.contains("TEAM_ID_PLACEHOLDER"), "a placeholder survived")
    }

    @Test("the widget's profile signs the Controls extension, and only beside the sync profile (ADR 0023)")
    func widgetProfileSignsTheExtension() throws {
        let both = try renderExportOptions(team: "ABCDE12345", profiles: ["Pesto Sync", "Pesto Controls"])
        #expect(both.code == 0, "\(both.output)")
        #expect(both.output.contains("<key>net.copypesto.pesto</key>\n\t\t<string>Pesto Sync</string>"))
        #expect(both.output.contains("<key>net.copypesto.pesto.controls</key>\n\t\t<string>Pesto Controls</string>"))
        let syncOnly = try renderExportOptions(team: "ABCDE12345", profiles: ["Pesto Sync"])
        #expect(syncOnly.code == 0)
        #expect(!syncOnly.output.contains("net.copypesto.pesto.controls"))
        #expect(try renderExportOptions(team: "ABCDE12345", profiles: ["", "Pesto Controls"]).code != 0)

        let makefile = try text("Makefile")
        #expect(makefile.contains("archive: check-widget-profile"), "a widget profile alone must stop the archive")
        #expect(
            makefile.contains("PESTO_WIDGET_CONDITION=PESTO_MAC_WIDGET PESTO_CONTROLS_MIN_MACOS=15.0,)"),
            "only WIDGET_PROFILE compiles the widget in and lowers the extension to macOS 15"
        )
    }

    @Test("a widget export checks both profiles before anything is notarized or shipped")
    func widgetExportChecksTheSigning() throws {
        let makefile = try text("Makefile")
        let export = try #require(makefile.range(of: "\nexport: "))
        let notarize = try #require(makefile.range(of: "\nnotarize: ", range: export.upperBound..<makefile.endIndex))
        let recipe = String(makefile[export.upperBound..<notarize.lowerBound])
        let app = "\"$(EXPORT_PATH)/Pesto.app\""
        #expect(recipe.contains("$(if $(SYNC_PROFILE),scripts/check-sync-signing.sh \(app),)"))
        #expect(recipe.contains("$(if $(WIDGET_PROFILE),scripts/check-widget-signing.sh \(app),)"))
        let exportArchive = try #require(recipe.range(of: "-exportArchive"))
        let check = try #require(recipe.range(of: "check-widget-signing.sh"))
        #expect(exportArchive.lowerBound < check.lowerBound, "the check runs on the exported app")
    }

    @Test("a build without WIDGET_PROFILE keeps the Controls extension at macOS 26, so macOS 15 never loads it")
    func controlsExtensionStaysAtMacOS26() throws {
        let spec = try text("Pesto.yml")
        let start = try #require(spec.range(of: "\n  PestoControls:\n"))
        let end = try #require(spec.range(of: "\n  PestoMobile:\n", range: start.upperBound..<spec.endIndex))
        let target = String(spec[start.upperBound..<end.lowerBound])
        #expect(target.contains("deploymentTarget: \"26.0\""))
        #expect(target.contains("PESTO_CONTROLS_MIN_MACOS: \"26.0\""))
        #expect(target.contains("MACOSX_DEPLOYMENT_TARGET: $(PESTO_CONTROLS_MIN_MACOS)"))
        // Without the app's own version: "1.15.0" holds the text this looks for.
        let settings = target.split(separator: "\n").filter { !$0.contains("MARKETING_VERSION") }
        #expect(!settings.contains { $0.contains("15.0") }, "the lower target belongs to the widget build only")
        let makefile = try text("Makefile")
        let mentions = makefile.components(separatedBy: "PESTO_CONTROLS_MIN_MACOS=").count - 1
        #expect(mentions == 1, "only the WIDGET_PROFILE branch of RELEASE_SIGNING lowers it")
    }

    @Test("a missing or malformed team id stops the export instead of signing with a bad one")
    func badTeamIDsAreRefused() throws {
        for team in ["", "abc", "ABCDE1234", "ABCDE123456", "$(APPLE_TEAM_ID)"] {
            #expect(try renderExportOptions(team: team).code != 0, "accepted '\(team)'")
        }
    }

    @Test("the archive and export steps both receive the team")
    func makefilePassesTheTeam() throws {
        let makefile = try text("Makefile")
        #expect(makefile.contains("DEVELOPMENT_TEAM=$(APPLE_TEAM_ID)"), "xcodebuild archive is not given the team")
        #expect(!makefile.contains("envsubst"), "the placeholder is rendered by scripts/render-export-options.sh")
        #expect(makefile.contains("scripts/render-export-options.sh"))
    }

    @Test("a clean checkout can install the pinned tools, and CI stops when the install fails")
    func installToolsWorksOnACleanCheckoutAndCIStopsOnFailure() throws {
        let script = try text("scripts/install-tools.sh")
        let mkdir = try #require(script.range(of: "mkdir -p \"$TOOLS\""))
        let firstFetch = try #require(script.range(of: "\nif [[ ! -x"))
        #expect(mkdir.lowerBound < firstFetch.lowerBound, "curl cannot write into a folder that does not exist yet")

        let workflow = try text(".github/workflows/ci.yml")
        #expect(
            !workflow.contains("echo \"$(scripts/install-tools.sh)\""),
            "echo hides the failure of the command inside it"
        )
    }

    @Test("every package the app builds with is pinned to a commit, not a tag")
    func packagesArePinnedToRevisions() throws {
        let project = try text("Pesto.yml")
        let block = try #require(project.components(separatedBy: "\npackages:\n").dropFirst().first?
            .components(separatedBy: "\ntargets:").first)
        var packages: [[String]] = []
        for line in block.components(separatedBy: "\n") where !line.isEmpty {
            if line.hasPrefix("  "),
               !line.hasPrefix("   ") { packages.append([line]) } else { packages[packages.count - 1].append(line) }
        }
        let external = packages.map { $0.joined(separator: "\n") }.filter { $0.contains("url:") }
        #expect(external.count == 2, "\(external)")
        for package in external {
            #expect(
                package.range(of: #"revision: "?[0-9a-f]{40}"?"#, options: .regularExpression) != nil,
                "not pinned by revision: \(package)"
            )
            #expect(!package.contains("exactVersion") && !package.contains("branch:"), "\(package)")
        }
    }

    @Test("every tool CI downloads is checked against a SHA-256 in tool-versions.env")
    func toolDownloadsAreChecksummed() throws {
        let versions = try text("scripts/tool-versions.env")
        let installer = try text("scripts/install-tools.sh")
        for tool in ["SWIFTFORMAT", "SWIFTLINT", "XCODEGEN"] {
            #expect(
                versions.range(of: "\(tool)_SHA256=[0-9a-f]{64}", options: .regularExpression) != nil,
                "\(tool) has no checksum"
            )
            #expect(installer.contains("$\(tool)_SHA256"), "\(tool) checksum is not checked")
        }
        #expect(installer.contains("shasum -a 256"))
        let workflow = try text(".github/workflows/ci.yml")
        #expect(!workflow.contains("brew install"), "an unpinned tool is installed in CI")
    }

    @Test("the committed package pins match Pesto.yml and cover the transitive packages too")
    func resolvedFileMatchesTheProject() throws {
        let resolved = try #require(JSONSerialization.jsonObject(
            with: Data(contentsOf: SourceTree.repositoryRoot.appendingPathComponent("Pesto.resolved"))
        ) as? [String: Any])
        let pins = try #require(resolved["pins"] as? [[String: Any]])
        let revisions = Dictionary(uniqueKeysWithValues: pins.compactMap { pin -> (String, String)? in
            guard let id = pin["identity"] as? String, let state = pin["state"] as? [String: Any],
                  let revision = state["revision"] as? String else { return nil }
            return (id, revision)
        })
        let project = try text("Pesto.yml")
        let pattern = /url: https:\/\/github\.com\/[^\/\s]+\/(\S+)\n\s+#[^\n]*\n\s+revision: ([0-9a-f]{40})/
        let pinned = project.matches(of: pattern).map { (String($0.1).lowercased(), String($0.2)) }
        #expect(pinned.count == 2, "Pesto.yml no longer pins Sparkle and swift-snapshot-testing by commit")
        for (identity, expected) in pinned {
            #expect(revisions[identity] == expected, "Pesto.resolved disagrees with Pesto.yml about \(identity)")
        }
        #expect(revisions["swift-syntax"] != nil && revisions["swift-custom-dump"] != nil, "transitive pins missing")
    }

    private struct ScriptRunResult {
        let code: Int32
        let output: String
        let fileURL: URL
    }

    private func renderIOSExportOptions(team: String) throws -> ScriptRunResult {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("ios-export-\(UUID().uuidString).plist")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [
            SourceTree.repositoryRoot.appendingPathComponent("scripts/render-ios-export-options.sh").path, team,
            out.path
        ]
        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let rendered = (try? String(contentsOf: out, encoding: .utf8)) ?? ""
        return ScriptRunResult(
            code: process.terminationStatus,
            output: rendered + (String(bytes: data, encoding: .utf8) ?? ""),
            fileURL: out
        )
    }

    private func runWriteASCKey(raw: String?) throws -> ScriptRunResult {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("asc-key-\(UUID().uuidString).p8")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [
            SourceTree.repositoryRoot.appendingPathComponent("scripts/write-asc-key.sh").path, out.path
        ]
        var env = ProcessInfo.processInfo.environment
        if let raw {
            env["ASC_PRIVATE_KEY_RAW"] = raw
        } else {
            env.removeValue(forKey: "ASC_PRIVATE_KEY_RAW")
        }
        process.environment = env
        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return ScriptRunResult(
            code: process.terminationStatus,
            output: String(bytes: data, encoding: .utf8) ?? "",
            fileURL: out
        )
    }

    @Test("render-ios-export-options renders a valid App Store Connect plist and rejects bad team IDs")
    func iosExportOptionsAreRendered() throws {
        let valid = try renderIOSExportOptions(team: "ABCDE12345")
        defer { try? FileManager.default.removeItem(at: valid.fileURL) }
        #expect(valid.code == 0, "\(valid.output)")
        #expect(valid.output.contains("<string>app-store-connect</string>"))
        #expect(valid.output.contains("<string>upload</string>"))
        #expect(valid.output.contains("<string>automatic</string>"))
        #expect(valid.output.contains("<key>uploadSymbols</key>"))
        #expect(valid.output.contains("<key>manageAppVersionAndBuildNumber</key>"))
        #expect(valid.output.contains("<string>ABCDE12345</string>"))

        let lint = Process()
        lint.executableURL = URL(fileURLWithPath: "/usr/bin/plutil")
        lint.arguments = ["-lint", valid.fileURL.path]
        try lint.run()
        lint.waitUntilExit()
        #expect(lint.terminationStatus == 0, "plutil -lint failed for iOS ExportOptions.plist")

        for bad in ["", "abc", "ABCDE1234", "ABCDE123456", "$(APPLE_TEAM_ID)"] {
            let res = try renderIOSExportOptions(team: bad)
            try? FileManager.default.removeItem(at: res.fileURL)
            #expect(res.code != 0, "accepted bad team ID '\(bad)'")
        }
    }

    @Test("write-asc-key supports raw and base64 PEMs, enforces 0600 permissions, and rejects invalid keys")
    func writeASCKeyHandlesPemAndBase64() throws {
        let samplePem = [
            "-----BEGIN PRIVATE KEY-----",
            "MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgTest",
            "-----END PRIVATE KEY-----",
            ""
        ].joined(separator: "\n")

        let rawResult = try runWriteASCKey(raw: samplePem)
        defer { try? FileManager.default.removeItem(at: rawResult.fileURL) }
        #expect(rawResult.code == 0, "\(rawResult.output)")
        let rawAttrs = try FileManager.default.attributesOfItem(atPath: rawResult.fileURL.path)
        let rawMode = (rawAttrs[.posixPermissions] as? NSNumber)?.intValue
        #expect(rawMode == 0o600, "expected 0600 permissions, got \(String(describing: rawMode))")
        #expect(try String(contentsOf: rawResult.fileURL, encoding: .utf8).contains("-----BEGIN PRIVATE KEY-----"))

        let b64 = Data(samplePem.utf8).base64EncodedString()
        let wrappedB64 = stride(from: 0, to: b64.count, by: 24).map { offset in
            let start = b64.index(b64.startIndex, offsetBy: offset)
            let end = b64.index(start, offsetBy: 24, limitedBy: b64.endIndex) ?? b64.endIndex
            return String(b64[start..<end])
        }.joined(separator: "\n")
        for encoded in [b64, wrappedB64] {
            let b64Result = try runWriteASCKey(raw: encoded)
            defer { try? FileManager.default.removeItem(at: b64Result.fileURL) }
            #expect(b64Result.code == 0, "\(b64Result.output)")
            let b64Attrs = try FileManager.default.attributesOfItem(atPath: b64Result.fileURL.path)
            let b64Mode = (b64Attrs[.posixPermissions] as? NSNumber)?.intValue
            #expect(b64Mode == 0o600)
            #expect(try String(contentsOf: b64Result.fileURL, encoding: .utf8).contains("-----END PRIVATE KEY-----"))
        }

        let nonPemBase64 = Data("just some random bytes".utf8).base64EncodedString()
        for bad in [nil, "", "not-a-pem-key", nonPemBase64] {
            let res = try runWriteASCKey(raw: bad)
            defer { try? FileManager.default.removeItem(at: res.fileURL) }
            #expect(res.code != 0, "accepted invalid ASC key")
            #expect(!FileManager.default.fileExists(atPath: res.fileURL.path), "left behind invalid key file")
        }
    }

    @Test("Makefile mobile archive and upload targets support ASC API signing, build numbers, and dry-run")
    func makefileMobileTargetsAreHeadlessReady() throws {
        let makefile = try text("Makefile")
        let archiveStart = try #require(makefile.range(of: "\narchive-mobile:"))
        let uploadStart = try #require(makefile.range(
            of: "\nupload-mobile:",
            range: archiveStart.upperBound..<makefile.endIndex
        ))
        let testMobileStart = try #require(makefile.range(
            of: "\ntest-mobile:",
            range: uploadStart.upperBound..<makefile.endIndex
        ))

        let archiveRecipe = String(makefile[archiveStart.upperBound..<uploadStart.lowerBound])
        let uploadRecipe = String(makefile[uploadStart.upperBound..<testMobileStart.lowerBound])

        #expect(archiveRecipe.contains("-authenticationKeyPath"))
        #expect(archiveRecipe.contains("-authenticationKeyID"))
        #expect(archiveRecipe.contains("-authenticationKeyIssuerID"))
        #expect(archiveRecipe.contains("MOBILE_BUILD_NUMBER"))
        #expect(archiveRecipe.contains("CURRENT_PROJECT_VERSION"))

        #expect(uploadRecipe.contains("scripts/render-ios-export-options.sh"))
        #expect(uploadRecipe.contains("DRY_RUN"))
        #expect(uploadRecipe.contains("APPLE_TEAM_ID"))
    }

    @Test("ios-app-store.yml replaces ios-app-store-screenshots.yml with retryable release-gated jobs")
    func iosAppStoreWorkflowIsHardened() throws {
        let legacyPath = SourceTree.repositoryRoot
            .appendingPathComponent(".github/workflows/ios-app-store-screenshots.yml")
        #expect(
            !FileManager.default.fileExists(atPath: legacyPath.path),
            "legacy ios-app-store-screenshots.yml should be removed"
        )

        let workflow = try text(".github/workflows/ios-app-store.yml")
        #expect(!workflow.contains("macos-latest"), "must target xcode-27 or ubuntu-24.04, not macos-latest")
        #expect(!workflow.contains("brew install"), "must use checksummed scripts/install-tools.sh, not brew install")
        #expect(workflow.contains("runs-on: xcode-27"))
        #expect(workflow.contains("runs-on: ubuntu-24.04"))
        #expect(workflow.contains("scripts/select-xcode.sh"))
        #expect(workflow.contains("scripts/install-tools.sh"))
        #expect(workflow.contains("cancel-in-progress: false"))

        let expectedJobs = [
            "render-artwork:", "upload-artwork:", "fetch-pictures:", "upload-pictures:", "upload-metadata:",
            "archive-build:", "upload-build:"
        ]
        for job in expectedJobs {
            #expect(workflow.contains(job), "missing job \(job)")
        }
        let jobs = try WorkflowJobs(file: "ios-app-store.yml")
        let fetch = try jobs.job("fetch-pictures")
        #expect(fetch.contains("scripts/app-store-media.sh fetch"))
        #expect(!fetch.contains("secrets."), "the job whose token can write must not hold the App Store Connect key")
        let pictures = try jobs.job("upload-pictures")
        #expect(pictures.contains("make upload-app-store-screenshots"), "a release would leave the old pictures up")
        #expect(pictures.contains("make upload-app-store-previews"))
        #expect(pictures.contains("make upload-app-store-motion"))
        #expect(!pictures.contains("contents: write"))
        #expect(try jobs.needs("upload-pictures") == ["fetch-pictures", "upload-metadata"])
        #expect(workflow.contains("ASC_WHATS_NEW"))
        let releaseEnvCount = workflow.components(separatedBy: "environment: release").count - 1
        #expect(releaseEnvCount == 5, "all 5 ASC/signing jobs must require environment: release")
        #expect(workflow.contains("if: always()"), "must clean up ephemeral ASC keys with if: always()")

        let artworkUploader = try text("scripts/upload-app-store-artwork.mjs")
        #expect(
            !artworkUploader.contains("sips"),
            "upload-app-store-artwork.mjs must use pure Node so upload-artwork runs on Linux"
        )

        let screenshotUploader = try text("scripts/upload-app-store-screenshots.mjs")
        #expect(
            !screenshotUploader.contains("sips"),
            "upload-app-store-screenshots.mjs must use pure Node"
        )
        #expect(
            screenshotUploader.contains("is in non-editable state"),
            "upload-app-store-screenshots.mjs must validate editableStates even when --version is specified"
        )
        #expect(
            workflow.contains("scripts/check-verify-receipt.sh"),
            "archive-build must verify the full gate receipt before archiving a live iOS build"
        )
        #expect(
            workflow.contains("scripts/check-release-version.sh"),
            "archive-build must validate iOS target versions and build number before archiving"
        )
    }
}
