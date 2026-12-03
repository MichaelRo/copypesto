// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// A notarization that Apple's service fails once used to rebuild the app on re-run. Build, notarize and publish are
/// jobs that hand over files, and each secret lives only in the job that uses it.
@Suite("Release job graph")
struct ReleaseJobGraphTests {
    private func release() throws -> WorkflowJobs {
        try WorkflowJobs(file: "release.yml")
    }

    @Test("the release is build, then notarize, then publish, each needing the one before")
    func whenNotarizingFails_thenOnlyNotarizeAndPublishRerun() throws {
        let workflow = try release()
        #expect(Set(workflow.jobs.keys) == ["verify-gate", "build", "notarize", "publish"])
        #expect(try workflow.needs("build") == ["verify-gate"])
        #expect(try workflow.needs("notarize") == ["build"])
        #expect(try workflow.needs("publish") == ["build", "notarize"])
    }

    @Test("a skipped verify-gate lets the build run only when the maintainer asked to skip it")
    func whenVerifyIsSkipped_thenOnlyAnExplicitSkipBuilds() throws {
        let workflow = try release()
        let gate = try workflow.job("verify-gate")
        #expect(gate.contains("inputs.skip_verify != true"))
        let build = try workflow.job("build")
        #expect(build.contains("if: always()"), "a skipped need would skip the build too")
        #expect(build.contains("needs.verify-gate.result == 'success'"))
        #expect(build.contains("needs.verify-gate.result == 'skipped'"))
        #expect(build.contains("inputs.skip_verify == true"), "a skip that was not asked for builds nothing")
    }

    @Test("each secret is named only in the job that needs it")
    func secretsStayInTheirJob() throws {
        let workflow = try release()
        let placement: [String: Set<String>] = [
            "APPLE_DEVELOPER_ID_P12": ["build", "notarize"],
            "APPLE_DEVELOPER_ID_PASSWORD": ["build", "notarize"],
            "APPLE_SYNC_PROFILE_B64": ["build"],
            "APPLE_WIDGET_PROFILE_B64": ["build"],
            "APPLE_TEAM_ID": ["build"],
            "APP_STORE_CONNECT_KEY_ID": ["notarize"],
            "APP_STORE_CONNECT_ISSUER_ID": ["notarize"],
            "APP_STORE_CONNECT_PRIVATE_KEY": ["notarize"],
            "SPARKLE_PRIVATE_KEY": ["publish"],
            "RELEASE_DISPATCH_TOKEN": ["publish"]
        ]
        for (secret, owners) in placement {
            let holders = Set(workflow.jobs.filter { $0.value.contains("secrets.\(secret)") }.keys)
            #expect(holders == owners, "\(secret) is in \(holders), expected \(owners)")
        }
        let allowed = Set(placement.keys).union(["GITHUB_TOKEN"])
        for (name, body) in workflow.jobs {
            let used = body.matches(of: /secrets\.([A-Z0-9_]+)/).map { String($0.1) }
            #expect(Set(used).isSubset(of: allowed), "\(name) reads an unlisted secret: \(used)")
        }
        #expect(try !(workflow.job("verify-gate")).contains("secrets."), "the gate holds no secret")
    }

    @Test("every job that holds a secret runs in the protected release environment")
    func secretJobsAreProtected() throws {
        let workflow = try release()
        for name in ["build", "notarize", "publish"] {
            #expect(try workflow.job(name).contains("environment: release"), "\(name) holds a secret unprotected")
        }
        #expect(try !(workflow.job("verify-gate")).contains("environment:"))
    }

    @Test("the signed app, the DMG and the Sparkle tool are handed over as artifacts, not rebuilt")
    func jobsHandOverFiles() throws {
        let workflow = try release()
        let build = try workflow.job("build")
        #expect(build.contains("actions/upload-artifact@"))
        #expect(build.contains("ditto -c -k --keepParent"), "a zip made by ditto keeps links, modes and the signature")
        #expect(!build.contains("make release"), "the build job stops at the export")
        #expect(build.contains("make export"))
        let notarize = try workflow.job("notarize")
        #expect(notarize.contains("actions/download-artifact@"))
        #expect(notarize.contains("actions/upload-artifact@"))
        #expect(notarize.contains("make notarize-app dmg-package"), "no archive or export again")
        let publish = try workflow.job("publish")
        #expect(publish.contains("actions/download-artifact@"))
        #expect(publish.contains("gh release create"))
        #expect(!publish.contains("make "), "the publish job builds nothing")
    }

    @Test("the Makefile's notarize and DMG steps run alone, and the full release still chains them")
    func makefileStepsStandAlone() throws {
        let makefile = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent("Makefile"), encoding: .utf8
        )
        #expect(makefile.contains("\nnotarize-app: ##"), "no prerequisite: it must not rebuild")
        #expect(makefile.contains("\ndmg-package: ##"))
        #expect(makefile.contains("\nnotarize: export "))
        #expect(makefile.contains("\ndmg: notarize "))
        #expect(makefile.contains("\nrelease: dmg "))
    }

    @Test("each job removes the credentials it created, even when it fails")
    func credentialsAreCleanedUp() throws {
        let workflow = try release()
        for name in ["build", "notarize", "publish"] {
            let job = try workflow.job(name)
            #expect(job.contains("if: always()"), "\(name) leaves credentials behind on failure")
        }
        #expect(try workflow.job("notarize").contains("security delete-keychain"))
        #expect(try workflow.job("build").contains("security delete-keychain"))
    }
}
