# SPDX-License-Identifier: MIT
import importlib.util
import os
import plistlib
import shutil
import subprocess
import tempfile
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SPEC = importlib.util.spec_from_file_location("prune", os.path.join(HERE, "prune.py"))
PRUNE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(PRUNE)

DAY = 86400


def git(cwd, *args):
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env.update(GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@example.invalid",
               GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@example.invalid",
               GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")
    done = subprocess.run(["git", *args], cwd=cwd, env=env, capture_output=True, text=True, check=True)
    return done.stdout.strip()


def write(path, text="x"):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as handle:
        handle.write(text)


class PruneTests(unittest.TestCase):
    def setUp(self):
        self.root = os.path.realpath(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root, ignore_errors=True)
        self.repo = os.path.join(self.root, "repo")
        self.derived = os.path.join(self.root, "DerivedData")
        os.makedirs(self.derived)
        os.makedirs(self.repo)
        git(self.repo, "init", "-q", "-b", "main")
        write(os.path.join(self.repo, ".gitignore"), ".build/\nlocal.md\n")
        git(self.repo, "add", ".")
        git(self.repo, "commit", "-qm", "first")
        self.later = time.time() + 30 * DAY
        self.busy = set()
        self.merged = {}

    def worktree(self, name, commit=False):
        path = os.path.join(self.root, name)
        git(self.repo, "worktree", "add", "-q", "-b", name, path)
        if commit:
            write(os.path.join(path, name + ".txt"))
            git(path, "add", ".")
            git(path, "commit", "-qm", name)
        return path

    def plan(self, now=None):
        return PRUNE.plan(PRUNE.Settings(
            repo=self.repo, current=self.repo, derived_data=self.derived, main_ref="main",
            merged_heads=self.merged, is_busy=lambda path: path in self.busy,
            now=now or self.later, home=self.root))

    def listed(self, plan, kind):
        return sorted(item.path for item in plan.items if item.kind == kind)

    def test_whenAWorktreeIsMergedCleanAndIdle_thenItIsListed(self):
        path = self.worktree("done")
        self.assertEqual(self.listed(self.plan(), "worktree"), [path])

    def test_whenABranchWasSquashMerged_thenItsPullRequestHeadProvesIt(self):
        path = self.worktree("squashed", commit=True)
        self.assertEqual(self.listed(self.plan(), "worktree"), [])
        self.merged["squashed"] = [git(path, "rev-parse", "HEAD")]
        self.assertEqual(self.listed(self.plan(), "worktree"), [path])

    def test_whenAWorktreeHasUnmergedCommits_thenItStays(self):
        self.worktree("open", commit=True)
        self.assertEqual(self.listed(self.plan(), "worktree"), [])

    def test_whenAWorktreeHasUncommittedOrUntrackedFiles_thenItStays(self):
        write(os.path.join(self.worktree("edited"), ".gitignore"), "changed\n")
        write(os.path.join(self.worktree("new"), "note.txt"))
        plan = self.plan()
        self.assertEqual(self.listed(plan, "worktree"), [])
        self.assertEqual([line.split(": ", 1)[1] for line in plan.held], ["uncommitted or untracked files"] * 2)

    def test_whenAWorktreeHoldsAnIgnoredFileThatIsNotBuildOutput_thenItStays(self):
        write(os.path.join(self.worktree("secrets"), "local.md"))
        plan = self.plan()
        self.assertEqual(self.listed(plan, "worktree"), [])
        self.assertIn("local.md", " ".join(plan.held))

    def test_whenAWorktreeWasUsedRecently_thenItStays(self):
        self.worktree("fresh")
        self.assertEqual(self.listed(self.plan(now=time.time() + 60), "worktree"), [])

    def test_whenAProcessUsesAWorktree_thenItStays(self):
        self.busy.add(self.worktree("running"))
        self.assertEqual(self.listed(self.plan(), "worktree"), [])

    def test_whenAWorktreeIsLocked_thenItStays(self):
        git(self.repo, "worktree", "lock", self.worktree("locked"))
        self.assertEqual(self.listed(self.plan(), "worktree"), [])

    def test_whenAWorktreeHoldsARelease_thenItStays(self):
        path = self.worktree("release")
        write(os.path.join(path, ".build", "xcode", "Pesto.xcarchive", "Info.plist"))
        self.assertEqual(self.listed(self.plan(), "worktree"), [])

    def test_whenABuildFolderIsStale_thenItIsListedAndDependenciesAreNot(self):
        for name in ("xcode", "checkouts", "repositories", "artifacts"):
            write(os.path.join(self.repo, ".build", name, "file"))
        self.assertEqual(self.listed(self.plan(), "build"), [os.path.join(self.repo, ".build", "xcode")])
        self.assertEqual(self.listed(self.plan(now=time.time() + 60), "build"), [])

    def test_whenABuildFolderHoldsARelease_thenItStaysUnlessItIsTheSizeCheck(self):
        write(os.path.join(self.repo, ".build", "xcode", "Pesto.xcarchive", "Info.plist"))
        write(os.path.join(self.repo, ".build", "size", "Pesto.xcarchive", "Info.plist"))
        self.assertEqual(self.listed(self.plan(), "build"), [os.path.join(self.repo, ".build", "size")])

    def test_whenThereAreManyGateRuns_thenOnlyTheOldOnesAreListed(self):
        runs = [f"2026110{day}-100000" for day in range(1, 6)]
        for run in runs:
            write(os.path.join(self.repo, ".build", "verify", run, "SUMMARY.txt"))
        expected = [os.path.join(self.repo, ".build", "verify", run) for run in runs[:2]]
        self.assertEqual(self.listed(self.plan(), "run"), expected)

    def test_whenAFolderBesideTheGateRunsIsNamedByHand_thenItDoesNotCountAsOneOfTheNewest(self):
        shots = os.path.join(self.repo, ".build", "ui-screenshots")
        for name in [f"2026110{day}-100000" for day in range(1, 5)] + ["review", "surface", "zoom"]:
            write(os.path.join(shots, name, "shot.png"))
        recent = self.plan(now=time.time() + 60)
        self.assertEqual(self.listed(recent, "run"), [os.path.join(shots, "20261101-100000")])
        self.assertEqual(self.listed(recent, "build"), [])
        self.assertEqual(self.listed(self.plan(), "build"),
                         [os.path.join(shots, name) for name in ("review", "surface", "zoom")])

    def test_whenDependenciesHoldADiskImage_thenNothingIsSaidAboutIt(self):
        write(os.path.join(self.repo, ".build", "SourcePackages", "checkouts", "Sparkle", "test.dmg"))
        plan = self.plan()
        self.assertEqual((self.listed(plan, "build"), plan.held), ([], []))

    def derived_folder(self, name, workspace):
        folder = os.path.join(self.derived, name)
        os.makedirs(folder)
        with open(os.path.join(folder, "info.plist"), "wb") as handle:
            plistlib.dump({"WorkspacePath": workspace}, handle)
        return folder

    def test_whenDerivedDataBelongsToAProjectThatIsGone_thenItIsListed(self):
        gone = self.derived_folder("Pesto-gone", os.path.join(self.root, "nowhere", "Pesto.xcodeproj"))
        self.derived_folder("Pesto-alive", self.repo)
        self.derived_folder("Other-gone", os.path.join(self.root, "nowhere", "Other.xcodeproj"))
        self.derived_folder("Pesto-volume", "/Volumes/Unplugged/Pesto.xcodeproj")
        self.assertEqual(self.listed(self.plan(), "derived"), [gone])

    def test_whenApplied_thenListedThingsGoAndTheBranchStays(self):
        path = self.worktree("done")
        theirs = self.derived_folder("Pesto-done", os.path.join(path, "Pesto.xcodeproj"))
        kept = self.worktree("open", commit=True)
        failures = PRUNE.apply(self.plan(), self.repo)
        self.assertEqual(failures, [])
        self.assertFalse(os.path.exists(path))
        self.assertFalse(os.path.exists(theirs))
        self.assertTrue(os.path.exists(kept))
        self.assertIn("done", git(self.repo, "branch", "--list", "done"))


if __name__ == "__main__":
    unittest.main()
