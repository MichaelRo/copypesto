// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// A release asks the maintainer once and holds every secret behind that approval: one `release` job in the protected
/// environment. A notarization that Apple's service fails retries in place, and a re-run of the job resumes from the
/// files an earlier attempt of the same run saved (the signed app, then the notarized DMG) instead of rebuilding.
@Suite("Release job graph")
struct ReleaseJobGraphTests {
    private func release() throws -> WorkflowJobs {
        try WorkflowJobs(file: "release.yml")
    }

    @Test("the release is the gate, then one release job that needs it")
    func whenReleasing_thenOneApprovedJobFollowsTheGate() throws {
        let workflow = try release()
        #expect(Set(workflow.jobs.keys) == ["verify-gate", "release"])
        #expect(try workflow.needs("release") == ["verify-gate"])
    }

    @Test("a skipped verify-gate lets the release run only when the maintainer asked to skip it")
    func whenVerifyIsSkipped_thenOnlyAnExplicitSkipReleases() throws {
        let workflow = try release()
        #expect(try workflow.job("verify-gate").contains("inputs.skip_verify != true"))
        let job = try workflow.job("release")
        #expect(job.contains("if: >-\n      ${{ always()"), "a skipped need would skip the release too")
        #expect(job.contains("needs.verify-gate.result == 'success'"))
        #expect(job.contains("needs.verify-gate.result == 'skipped'"))
        #expect(job.contains("inputs.skip_verify == true"), "a skip that was not asked for releases nothing")
    }

    @Test("every secret is behind the one approval: only the release job names one, in the protected environment")
    func whenAnyJobNamesASecret_thenItIsTheApprovedReleaseJob() throws {
        let workflow = try release()
        let release = try workflow.job("release")
        #expect(release.contains("    environment: release\n"))
        for (name, body) in workflow.jobs where name != "release" {
            #expect(!body.contains("secrets."), "\(name) holds a secret outside the approved job")
            #expect(!body.contains("environment:"), "\(name) would ask for a second approval")
        }
        for secret in [
            "APPLE_DEVELOPER_ID_P12", "APPLE_DEVELOPER_ID_PASSWORD", "APP_STORE_CONNECT_PRIVATE_KEY",
            "SPARKLE_PRIVATE_KEY", "RELEASE_DISPATCH_TOKEN"
        ] {
            #expect(release.contains("secrets.\(secret)"), "\(secret) is no longer used: drop it from this list")
        }
    }

    @Test("a re-run resumes from the last saved step: the app is not rebuilt, a notarized DMG is not notarized again")
    func whenTheJobIsRerun_thenItResumesFromItsCheckpoints() throws {
        let job = try release().job("release")
        for checkpoint in ["release-app", "release-dmg"] {
            #expect(job.contains("name: \(checkpoint)"), "\(checkpoint) is saved and looked up")
        }
        #expect(job.matches(of: /continue-on-error: true/).count >= 2, "a first attempt has nothing to resume from")
        #expect(job.contains("if: env.HAVE_APP != 'true'"), "the archive and export run only without a saved app")
        #expect(job.contains("if: env.HAVE_DMG != 'true'"), "notarization runs only without a saved DMG")
        #expect(job.matches(of: /overwrite: true/).count >= 2)
        #expect(job.contains("ditto -c -k --keepParent"), "a zip made by ditto keeps links, modes and the signature")
        #expect(job.contains("make export"))
        #expect(!job.contains("make release"), "the stages run one by one, so each can be skipped")
    }

    @Test("Apple's notary service failing once is retried in place, not by a new approval")
    func whenNotarizationFailsOnce_thenItRetries() throws {
        let job = try release().job("release")
        #expect(job.contains("scripts/retry.sh 3 60 make notarize-app"))
        #expect(job.contains("scripts/retry.sh 3 60 make dmg-package"))
    }

    @Test("publishing twice does not fail: a release made by an earlier attempt is kept")
    func whenTheReleaseAlreadyExists_thenPublishSkipsCreating() throws {
        let job = try release().job("release")
        #expect(job.contains("gh release view \"$TAG\""))
        #expect(job.contains("gh release create"))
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

    @Test("the release job removes the credentials it created, even when it fails")
    func credentialsAreCleanedUp() throws {
        let job = try release().job("release")
        #expect(job.contains("if: always()"))
        #expect(job.contains("security delete-keychain"))
        #expect(job.contains("sparkle.key"))
    }
}
