# SPDX-License-Identifier: MIT
from datetime import datetime, timezone
import importlib.util
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SPEC = importlib.util.spec_from_file_location("verify_delta", os.path.join(HERE, "verify_delta.py"))
DELTA = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(DELTA)


class PlanTests(unittest.TestCase):
    def test_whenOnlyTheIPhoneAppChanged_thenEveryMacStepIsCarried(self):
        plan = DELTA.plan(["Sources/Mobile/ClipCard.swift", "Tests/PestoMobileUITests/CardTapUITests.swift"])
        self.assertEqual(plan["run"], DELTA.ALWAYS + ["mobile"])
        self.assertEqual(plan["carried"], DELTA.MAC)

    def test_whenOnlyTheMacAppChanged_thenOnlyTheSimulatorsAreCarried(self):
        self.assertEqual(DELTA.plan(["Sources/Features/Grid/GridView.swift"])["carried"], ["mobile"])

    def test_whenOnlyAMacTestChanged_thenTheMeasurementsAreCarriedToo(self):
        plan = DELTA.plan(["Tests/PestoUITests/SearchEditShortcutsUITests.swift"])
        self.assertEqual(plan["run"], DELTA.ALWAYS + ["hosted"])

    def test_whenDocsOrCoreTestsChanged_thenTheQuickStepsStillRun(self):
        plan = DELTA.plan(["docs/testing.md", "CHANGELOG.md", "Tests/PestoCoreTests/CardTapTests.swift"])
        self.assertEqual(plan["run"], DELTA.ALWAYS)

    def test_whenSharedOrUnknownFilesChanged_thenEverythingRuns(self):
        for path in [
            "Sources/ExtensionCore/Runtime/Setting.swift", "Sources/Core/Storage/HistoryRow.swift",
            "Sources/Shared/Motion.swift", "Sources/Widget/RecentClipsView.swift",
            "Sources/Resources/Localizable.xcstrings", "Sources/CoreNetworking/BoundedDownload.swift",
            "Sources/NewFolder/New.swift", "Sources/Mobile/Pesto.entitlements", "Sources/App/Info.plist",
            "scripts/verify.sh", "scripts/verify_delta.py", "Package.swift", "Pesto.yml", "Makefile", "brand-new-file",
        ]:
            with self.subTest(path=path):
                self.assertEqual(DELTA.plan([path])["carried"], [])

    def test_whenCoreTestsTheIPhoneTargetCompilesChanged_thenTheSimulatorsRun(self):
        for path in ["Tests/PestoCoreTests/Sync/FakeFolder.swift", "Tests/PestoCoreTests/Fixtures/v1_1_0_store.store"]:
            self.assertIn("mobile", DELTA.plan([path])["run"], path)

    def test_everySourceFolderIsNamedByARuleOrRunsEverything(self):
        root = pathlib.Path(HERE).parent
        named = {prefix for prefixes, _ in DELTA.RULES for prefix in prefixes}
        for prefix in named:
            self.assertTrue((root / prefix).is_dir(), f"{prefix} is gone; remove its rule")

    def test_noRuleHidesAFolderTheOtherAppBuilds(self):
        """Reads Pesto.yml: a folder one side's rule claims must not be a source of the other side's targets."""
        side, sources = None, {"mac": set(), "mobile": set()}
        for line in (pathlib.Path(HERE).parent / "Pesto.yml").read_text().splitlines():
            if line.startswith("  ") and not line.startswith("   ") and line.rstrip().endswith(":"):
                name, side = line.strip().rstrip(":"), None
                if name in MAC_TARGETS:
                    side = "mac"
                elif name in MOBILE_TARGETS:
                    side = "mobile"
            stripped = line.strip().removeprefix("- ").removeprefix("path: ")
            if side and line.strip().startswith("- ") and stripped.startswith(("Sources/", "Tests/")):
                sources[side].add(stripped)
        self.assertGreater(len(sources["mac"]), 10)
        self.assertGreater(len(sources["mobile"]), 10)
        for path in sources["mac"]:
            self.assertTrue(set(DELTA.steps_reached(path + "/x.swift")) & set(DELTA.MAC), path)
        for path in sources["mobile"]:
            self.assertIn("mobile", DELTA.steps_reached(path + "/x.swift"), path)


MAC_TARGETS = {"Pesto", "PestoCoreMacFramework", "PestoCoreNetworkingMacLibrary", "PestoMediaHelper",
               "PestoImageDecoder", "PestoControls", "PestoCLI", "PestoTests", "PestoUITests", "PestoSnapshotTests"}
MOBILE_TARGETS = {"PestoMobile", "PestoExtensionCoreFramework", "PestoMobileUIFramework", "PestoCoreFramework",
                  "PestoCoreNetworkingLibrary", "PestoShare", "PestoAutoFill", "PestoKeyboard", "PestoWidget",
                  "PestoMobileTests", "PestoMobileUITests"}


NOW = datetime(2026, 12, 31, 12, tzinfo=timezone.utc)


class ReceiptTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        self.repo = self.folder.name
        self.git("init", "-q")
        self.git("config", "user.email", "test@example.com")
        self.git("config", "user.name", "Test")
        self.base = self.commit("Sources/Features/A.swift")

    def git(self, *arguments):
        return subprocess.run(
            ["git", *arguments], cwd=self.repo, capture_output=True, text=True, check=True
        ).stdout.strip()

    def commit(self, path, text="x"):
        file = pathlib.Path(self.repo) / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text)
        self.git("add", "-A")
        self.git("commit", "-q", "-m", path)
        return self.git("rev-parse", "HEAD")

    def note(self, commit, **changes):
        receipt = {"tree": self.git("rev-parse", f"{commit}^{{tree}}"), "commit": commit, "dirty": False,
                   "full_gate": True, "result": "PASS", "timestamp": "2026-12-30T10:00:00Z", **changes}
        self.git("notes", "--ref=verify", "add", "-f", "-m", json.dumps(receipt), commit)

    def receipt(self, commit, steps):
        return {"commit": commit, "timestamp": "2026-12-31T10:00:00Z", "carried": {"commit": self.base, "steps": steps}}

    def test_whenOnlyThePhoneChangedSinceAWholePass_thenMacStepsMayBeCarried(self):
        self.note(self.base)
        head = self.commit("Sources/Mobile/B.swift")
        self.assertEqual(DELTA.find_base(self.repo, now=NOW), self.base)
        self.assertIsNone(DELTA.check(self.repo, self.receipt(head, DELTA.MAC)))

    def test_whenAMacFileChanged_thenAReceiptThatCarriesTheMacIsRefused(self):
        self.note(self.base)
        head = self.commit("Sources/Features/A.swift", "changed")
        self.assertIn("hosted", DELTA.check(self.repo, self.receipt(head, DELTA.MAC)))

    def test_whenAFileMovesOutOfTheMacApp_thenTheMacStepsRun(self):
        self.note(self.base)
        (pathlib.Path(self.repo) / "Sources/Mobile").mkdir(parents=True)
        self.git("mv", "Sources/Features/A.swift", "Sources/Mobile/A.swift")
        self.git("commit", "-q", "-m", "move")
        self.assertIn("hosted", DELTA.plan(DELTA.changed_files(self.repo, self.base, "HEAD"))["run"])

    def test_whenTheEarlierGateWasNotWhole_thenNothingIsCarriedFromIt(self):
        head = self.commit("Sources/Mobile/B.swift")
        for changes in [{"result": "FAIL"}, {"full_gate": False}, {"scoped": True}, {"dirty": True},
                        {"tree": "0" * 40}, {"timestamp": "2026-12-01T10:00:00Z"}, {"timestamp": ""},
                        {"results_from": "2026-12-01T10:00:00Z"}, {"results_from": ""}, {"carried": {"commit": "x", "steps": ["mobile"]}}]:
            with self.subTest(changes=changes):
                self.note(self.base, **changes)
                self.assertIsNone(DELTA.find_base(self.repo, now=NOW))
                self.assertIsNotNone(DELTA.check(self.repo, self.receipt(head, DELTA.MAC)))

    def test_whenTheReceiptNamesNoGate_thenItIsRefused(self):
        self.assertIsNotNone(DELTA.check(self.repo, {"commit": self.base, "carried": {"steps": ["hosted"]}}))

    def test_whenARunIsResumed_thenItsCarriedStepsAndAgeAreKnown(self):
        meta = pathlib.Path(self.repo) / "run-meta.json"
        for content, expected in [
            ({"timestamp": "T1"}, "-\t-\tT1"),
            ({"timestamp": "T2", "results_from": "T1", "carried": {"commit": "abc", "steps": ["hosted", "memory"]}},
             "abc\thosted memory\tT1"),
        ]:
            meta.write_text(json.dumps(content))
            out = subprocess.run([sys.executable, str(pathlib.Path(HERE) / "verify_delta.py"), "origin", "--meta", str(meta)],
                                 capture_output=True, text=True, check=True).stdout
            self.assertEqual(out.strip("\n"), expected)


if __name__ == "__main__":
    unittest.main()
