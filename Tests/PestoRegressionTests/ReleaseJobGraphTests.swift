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

    @Test(
        "the full gate's receipt, a git note pushed from the Mac that ran it, is checked on Ubuntu before versions"
    )
    func whenReleasingWithoutSkip_thenTheFullGateReceiptIsCheckedFirst() throws {
        let workflow = try release()
        let fetch = "git fetch --no-tags origin refs/notes/verify:refs/notes/verify"
        let gate = try workflow.job("verify-gate")
        #expect(
            gate.contains("runs-on: ubuntu-24.04"),
            "verify-gate should run on ubuntu-24.04 without burning a Mac runner"
        )
        #expect(!gate.contains("scripts/verify.sh --no-ui"), "verify-gate should not duplicate ci.yml's non-UI Mac run")
        let fetched = try #require(gate.range(of: fetch), "verify-gate never fetches the receipt")
        let checked = try #require(gate.range(of: "run: scripts/check-verify-receipt.sh"))
        let versionChecked = try #require(gate.range(of: "scripts/check-release-version.sh --platform macos"))
        #expect(
            fetched.lowerBound < checked.lowerBound && checked.lowerBound < versionChecked.lowerBound,
            "a missing receipt must fail before the version check"
        )
        let job = try workflow.job("release")
        let releaseFetch = try #require(job.range(of: fetch), "make archive checks a receipt the runner never fetched")
        let archive = try #require(job.range(of: "- name: Archive and export, signed"))
        #expect(releaseFetch.lowerBound < archive.lowerBound)
    }

    @Test("a resumed checkpoint is checked before it is used, and the saved DMG does not outlive the run's re-runs")
    func whenResumingFromACheckpoint_thenItIsVerifiedFirst() throws {
        let job = try release().job("release")
        #expect(job.contains("shasum -a 256 -c Pesto-*.dmg.sha256"), "a resumed DMG must match its checksum")
        #expect(
            job.contains("codesign --verify --strict --deep .build/xcode/export/Pesto.app"),
            "a resumed app must still carry a valid signature"
        )
        let dmgUpload = try #require(job.components(separatedBy: "name: release-dmg\n").last)
        #expect(dmgUpload.prefix(400).contains("retention-days:"), "a pre-release DMG stays downloadable for 90 days")
    }

    @Test("a GitHub release an earlier attempt made is kept only when it holds this run's DMG")
    func whenTheReleaseExists_thenItsAssetsAreCheckedAgainstThisRun() throws {
        let job = try release().job("release")
        #expect(job.contains("gh release view \"$TAG\" --json assets"), "existence alone says nothing of its files")
        #expect(job.contains("gh release upload \"$TAG\""), "a release missing an asset gets it")
        #expect(job.contains("does not match this run"), "a different DMG fails instead of being kept")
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
            "SPARKLE_PRIVATE_KEY"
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

    @Test(
        "workflow_dispatch dry_run signs and notarizes without creating a GitHub release or uploading public artifacts"
    )
    func whenDryRun_thenReleasePublishAndDispatchAreSkipped() throws {
        let workflow = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent(".github/workflows/release.yml"),
            encoding: .utf8
        )
        #expect(workflow.contains("dry_run:"))
        let job = try release().job("release")
        let gate = "!(github.event_name == 'workflow_dispatch' && inputs.dry_run == true)"
        #expect(
            job.components(separatedBy: gate).count == 5,
            "version check, checkpoint uploads, and release creation must all check dry_run"
        )
        #expect(
            job.contains("Summarize dry run"),
            "dry_run should write a non-secret summary to GITHUB_STEP_SUMMARY"
        )
    }

    @Test("ephemeral credentials are written with umask 077 and AuthKey.p8 is deleted immediately after import")
    func whenWritingCredentialFiles_thenPermissionsAreRestrictedAndCleanedUp() throws {
        let job = try release().job("release")
        #expect(job.contains("(umask 077 && printf '%s' \"$P12_BASE64\" | base64 --decode > \"$P12_FILE\")"))
        #expect(job.contains("(umask 077 && printf '%s' \"$ASC_PRIVATE_KEY\" | base64 --decode > \"$ASC_KEY_PATH\")"))
        #expect(job.contains("(umask 077 && printf '%s\\n' \"$SPARKLE_PRIVATE_KEY\" > \"$SPARKLE_KEY_PATH\")"))

        let storeCreds = try #require(job.range(of: "xcrun notarytool store-credentials"))
        let nextStep = try #require(job.range(
            of: "- name: Notarize and staple the app",
            range: storeCreds.upperBound..<job.endIndex
        ))
        let credsBlock = String(job[storeCreds.upperBound..<nextStep.lowerBound])
        #expect(
            credsBlock.contains("rm -f \"$ASC_KEY_PATH\""),
            "AuthKey.p8 should be removed right after notarytool store-credentials"
        )
    }

    @Test("Sparkle EdDSA signature output is validated before writing to GITHUB_ENV")
    func whenSparkleSignsDMG_thenSignatureFormatIsValidated() throws {
        let job = try release().job("release")
        let signStep = try #require(job.range(of: "- name: Sign DMG with Sparkle EdDSA key"))
        let nextStep = try #require(job.range(
            of: "- name: Create GitHub Release",
            range: signStep.upperBound..<job.endIndex
        ))
        let signBlock = String(job[signStep.upperBound..<nextStep.lowerBound])
        #expect(
            signBlock.contains("sparkle:edSignature="),
            "must validate expected Sparkle EdDSA signature format before GITHUB_ENV"
        )
        let formatCheck = try #require(signBlock.range(of: "sparkle:edSignature="))
        let envWrite = try #require(signBlock.range(of: "echo \"SPARKLE_SIG=$SPARKLE_SIG\" >> \"$GITHUB_ENV\""))
        #expect(formatCheck.lowerBound < envWrite.lowerBound)
        #expect(
            signBlock.contains("SPARKLE_PRIVATE_KEY secret is required for a live release"),
            "a live release must fail when SPARKLE_PRIVATE_KEY is missing"
        )
        #expect(signBlock.contains(".dmg.sparkle"), "must write .dmg.sparkle artifact alongside the DMG")
    }

    @Test("release checks version consistency and avoids racing Homebrew or dispatching unused docs sync")
    func whenReleasing_thenVersionCheckedAndNoUnusedDownstreamDispatch() throws {
        let raw = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent(".github/workflows/release.yml"),
            encoding: .utf8
        )
        #expect(!raw.contains("tags:\n"), "unused v* tag trigger should not bypass main-only environment rules")
        let gate = try release().job("verify-gate")
        #expect(gate.contains("scripts/check-release-version.sh --platform macos"))
        #expect(gate.contains("scripts/check-release-version.sh --platform macos --skip-appcast"))
        let job = try release().job("release")
        #expect(job.contains("scripts/check-release-version.sh --platform macos"))
        #expect(job.contains("Pesto-${VERSION}.dmg.sparkle"))
        #expect(!job.contains("homebrew-copypesto"), "Homebrew cask bump must not race /appcast.xml")
        #expect(!job.contains("copypesto-website/dispatches"), "unused app-docs-updated dispatch was dropped (WEB-006)")
        #expect(!job.contains("RELEASE_DISPATCH_TOKEN"), "unused dispatch PAT should not be referenced")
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
