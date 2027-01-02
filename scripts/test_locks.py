# SPDX-License-Identifier: MIT
"""scripts/lib-lock.sh and every script and make target that must start through it (docs/testing.md, "One heavy job at a time")."""
import os
import pathlib
import re
import shutil
import signal
import subprocess
import tempfile
import time
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCRIPTS = ROOT / "scripts"

# A stand-in for the real tool: notes what it was asked and starts the command, as the real one does.
STAND_IN = """#!/bin/bash
printf '%s\\n' "$*" >> "$HOME/asked"
[ -z "${REFUSE:-}" ] || exit 75
shift
names=""
while [ "$1" != "--" ]; do case "$1" in --label) shift 2 ;; *) names="$names $1"; shift ;; esac; done
shift
MAC_LOCK_PID=$$ MAC_LOCK_ASKED="${names# }" exec "$@"
"""

SCREEN = re.compile(r"PestoUITests|-scheme Pesto(?!Mobile)[^|]*\btest\b|Contents/MacOS/Pesto\"? |--args -UITestMode")
SIMULATOR = re.compile(r"PestoMobileUITests|-scheme PestoMobile\w*[^|]*\btest\b|xcodebuild test")
# They name one of these without starting it.
ONLY_NAMED = {"check-macos-size.sh", "check-release-build.sh", "lib-lock.sh", "test-movie-appearance.sh"}


def code(path):
    lines = path.read_text().replace("\\\n", " ").splitlines()
    return [line for line in lines if not line.lstrip().startswith("#")]


class LockLibraryTests(unittest.TestCase):
    def setUp(self):
        self.home = pathlib.Path(tempfile.mkdtemp(prefix="lock-home-"))
        self.folder = self.home / "a folder"
        (self.folder / "scripts").mkdir(parents=True)
        for name in ("lib-lock.sh", "with-locks.sh"):
            shutil.copy(SCRIPTS / name, self.folder / "scripts" / name)
        self.write("job.sh", 'take_locks heavy screen -- "$@"\ncd "$(dirname "$0")/.."\nprintf "%s|" ran "$@"\n')
        self.environment = {k: v for k, v in os.environ.items() if k != "CI" and not k.startswith("MAC_LOCK")}
        self.environment["HOME"] = str(self.home)

    def tearDown(self):
        shutil.rmtree(self.home)

    def write(self, name, body):
        path = self.folder / "scripts" / name
        path.write_text('#!/usr/bin/env bash\nset -euo pipefail\nsource "$(dirname "$0")/lib-lock.sh"\n' + body)
        path.chmod(0o755)

    def install(self):
        tool = self.home / ".local/bin/mac-lock"
        tool.parent.mkdir(parents=True)
        tool.write_text(STAND_IN)
        tool.chmod(0o755)

    def asked(self):
        note = self.home / "asked"
        return note.read_text().splitlines() if note.exists() else []

    def start(self, *command, folder="", **extra):
        return subprocess.run(command, cwd=self.folder / folder, env=dict(self.environment, **extra), stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, universal_newlines=True, timeout=30)

    def test_when_the_tool_is_missing_then_the_script_runs_without_a_lock(self):
        self.assertEqual(self.start("scripts/job.sh", "a b", "c").stdout, "ran|a b|c|")
        self.assertEqual(self.start("scripts/with-locks.sh", "heavy", "--", "echo", "a b").stdout, "a b\n")

    def test_when_the_tool_is_there_then_the_script_runs_once_with_its_arguments_however_it_is_called(self):
        self.install()
        for folder, command in (("", ["scripts/job.sh"]), ("scripts", ["./job.sh"]), ("scripts", ["bash", "job.sh"]),
                                ("", ["bash", "scripts/job.sh"]), ("", [str(self.folder / "scripts/job.sh")])):
            with self.subTest(command):
                answer = self.start(*command, "a b", "*", "", folder=folder)
                self.assertEqual(answer.stdout, "ran|a b|*||", answer.stderr)
        asked = self.asked()
        self.assertEqual(len(asked), 5)
        self.assertTrue(asked[0].startswith("run heavy screen --label job.sh a b"), asked[0])

    def test_when_it_has_no_arguments_then_it_still_runs(self):
        self.install()
        self.assertEqual(self.start("scripts/job.sh").stdout, "ran|")

    def test_when_on_a_runner_or_turned_off_then_nothing_is_asked(self):
        self.install()
        for extra in ({"CI": "true"}, {"MAC_LOCK": "off"}):
            self.assertEqual(self.start("scripts/job.sh", **extra).stdout, "ran|")
            self.assertEqual(self.start("scripts/with-locks.sh", "vm", "--", "echo", "x", **extra).stdout, "x\n")
        self.assertEqual(self.asked(), [])

    def test_when_the_lock_is_busy_then_the_script_does_nothing_and_says_75(self):
        self.install()
        answer = self.start("scripts/job.sh", REFUSE="1")
        self.assertEqual((answer.returncode, answer.stdout), (75, ""))

    def test_when_a_script_starts_another_then_the_other_asks_too(self):
        self.install()
        self.write("outer.sh", 'take_locks heavy -- "$@"\n"$(dirname "$0")/job.sh" inner\n')
        self.assertEqual(self.start("scripts/outer.sh").stdout, "ran|inner|")
        self.assertEqual(len(self.asked()), 2)

    def test_when_a_job_with_one_lock_becomes_a_script_that_needs_more_then_it_asks_for_them(self):
        self.install()
        self.assertEqual(self.start("scripts/with-locks.sh", "heavy", "--", "scripts/job.sh").stdout, "ran|")
        self.assertEqual(len(self.asked()), 2)

    def test_when_the_gate_starts_then_it_asks_for_what_its_part_needs(self):
        self.install()
        shutil.copy(SCRIPTS / "verify.sh", self.folder / "scripts/verify.sh")
        expected = {(): "heavy screen", ("--no-ui",): "heavy screen", ("--local-only", "--verbose"): "heavy screen",
                    ("--stage=app",): "heavy screen", ("--resume", "some/run"): "heavy screen", ("--since-pass",): "heavy screen",
                    ("--stage=mobile", "--no-ui"): "heavy"}
        for arguments, names in expected.items():
            with self.subTest(arguments):
                (self.home / "asked").unlink(missing_ok=True)
                answer = self.start("scripts/verify.sh", *arguments, REFUSE="1", VERIFY_CAFFEINATED="1")
                self.assertEqual(answer.returncode, 75, answer.stderr)
                asked = self.asked()
                self.assertEqual(len(asked), 1)
                self.assertTrue(asked[0].startswith("run %s --label verify.sh" % names), asked[0])
                self.assertTrue(asked[0].endswith(" ".join(("verify.sh",) + arguments)), asked[0])

    def test_when_the_gate_runs_only_core_tests_then_it_asks_for_nothing(self):
        text = "\n".join(code(SCRIPTS / "verify.sh"))
        start = text.index("gate_locks() {")
        function = text[start:text.index("\n}", start) + 2]
        for flags, names in (("FAST=1", ""), ("STAGE=core", ""), ("STAGE=mobile", "heavy"), ("STAGE=app", "heavy screen"), ("", "heavy screen")):
            answer = subprocess.run(["bash", "-uc", "FAST=0 SCOPED=0 STAGE=\n%s\n%s\ngate_locks" % (flags, function)], stdout=subprocess.PIPE, universal_newlines=True)
            self.assertEqual(answer.stdout.strip(), names, flags)

    def test_when_only_the_plan_is_printed_then_the_gate_asks_for_nothing(self):
        self.install()
        shutil.copy(SCRIPTS / "verify.sh", self.folder / "scripts/verify.sh")
        self.assertIn("hosted", self.start("scripts/verify.sh", VERIFY_PRINT_PLAN="1", VERIFY_CAFFEINATED="1").stdout)
        self.assertEqual(self.asked(), [])


    def test_when_the_lock_is_busy_then_make_says_so_and_runs_nothing_else(self):
        self.install()
        tool = self.home / ".local/bin/mac-lock"
        tool.write_text(STAND_IN.replace("|| exit 75", '|| { echo "mac-lock: BUSY" >&2; exit 75; }'))
        shutil.copy(ROOT / "Makefile", self.folder)
        for name in ("export-marketing-images.sh", "encode-marketing-loops.sh"):
            self.write(name, "echo LATER\n")
        for target in ("bench-sync", "bench-undo", "marketing-images", "marketing-loops", "test-snapshots", "test", "test-mobile"):
            with self.subTest(target):
                answer = self.start("make", "-o", "generate", target, REFUSE="1", PESTO_SNAPSHOT_OS_OVERRIDE="1")
                self.assertNotEqual(answer.returncode, 0)
                self.assertIn("mac-lock: BUSY", answer.stderr)
                self.assertNotIn("LATER", answer.stdout)

    def part_of_the_gate(self, start, end):
        text = (SCRIPTS / "verify.sh").read_text()
        first = text.index(start)
        return text[first:text.index(end, first) + len(end)]

    def test_when_the_gate_is_killed_then_its_sampler_ends(self):
        sampler = self.part_of_the_gate("  ( while ", "done ) &").replace("sleep 5", "sleep 0.1")
        job = subprocess.Popen(["bash", "-c", "%s\necho $!; sleep 30" % sampler], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                               env=dict(self.environment, LOGS=str(self.home)), universal_newlines=True)
        helper = int(job.stdout.readline())
        job.kill()
        job.wait()
        job.stdout.close()
        self.assertTrue(self.ends(helper), "the sampler outlived its gate")

    def test_when_the_launcher_inside_the_gate_is_killed_then_its_job_still_holds_what_the_gate_held(self):
        launcher = self.part_of_the_gate("run_with_timeout() {", "\nPY\n}")
        note, lock = self.home / "pid", self.home / "lock"
        script = launcher + '\nexec 120>"%s"\nrun_with_timeout 60 bash -c \'echo "$PPID $$" > "$0.new"; mv "$0.new" "$0"; exec sleep 30\' "%s"' % (lock, note)
        job = subprocess.Popen(["bash", "-c", script], env=self.environment, stderr=subprocess.DEVNULL)
        end = time.monotonic() + 10
        while not note.exists() and time.monotonic() < end:
            time.sleep(0.02)
        python, work = map(int, note.read_text().split())
        os.kill(python, signal.SIGKILL)
        job.wait()
        holders = subprocess.run(["/usr/sbin/lsof", "-t", str(lock)], stdout=subprocess.PIPE, universal_newlines=True).stdout.split()
        os.kill(work, signal.SIGKILL)
        self.assertEqual(holders, [str(work)])

    def ends(self, pid):
        end = time.monotonic() + 5
        while time.monotonic() < end:
            try:
                os.kill(pid, 0)
            except ProcessLookupError:
                return True
            time.sleep(0.05)
        os.kill(pid, signal.SIGKILL)
        return False


class EveryHeavyJobTests(unittest.TestCase):
    """A script that runs the app or its UI tests without a lock can spoil a gate or a recording of another session."""

    def scripts(self):
        found = [path for path in SCRIPTS.rglob("*.sh") if path.name not in ONLY_NAMED and "vm" not in path.parts]
        self.assertGreater(len(found), 50)
        return found

    def test_when_a_script_runs_the_app_or_its_tests_then_it_takes_the_locks_before_it_changes_folder(self):
        checked = 0
        for path in self.scripts():
            lines = code(path)
            text = "\n".join(lines)
            screen, simulator = SCREEN.search(text), SIMULATOR.search(text)
            if not (screen or simulator) or path.name == "store-simulator.sh":
                continue
            checked += 1
            with self.subTest(path.name):
                taken = [i for i, line in enumerate(lines) if "take_locks heavy" in line or "take_locks $" in line]
                self.assertTrue(taken, "%s takes no lock" % path.name)
                if screen and path.name not in ("verify.sh",):
                    self.assertIn("take_locks heavy screen", text)
                moved = [i for i, line in enumerate(lines) if re.match(r"\s*cd ", line)]
                sourced = [i for i, line in enumerate(lines) if "lib-lock.sh" in line]
                self.assertLess(sourced[0], min(moved, default=len(lines)), "lib-lock.sh finds the script's own path, so it comes before cd")
        self.assertGreater(checked, 20)

    def test_when_a_script_starts_a_virtual_mac_then_it_takes_a_place(self):
        found = [path for path in (SCRIPTS / "vm").glob("vm-*.sh") if path.name != "vm-lib.sh"]
        self.assertGreater(len(found), 5)
        for path in found:
            names = "vm vm" if "two-mac" in path.name else "vm"
            self.assertIn('take_locks %s -- "$@"' % names, path.read_text(), path.name)
        self.assertIn("exec_locked vm --alone -- tart run", (ROOT / ".claude/skills/pesto-qa/scripts/qa-vm").read_text())

    def test_when_a_make_target_runs_tests_then_it_goes_through_the_locks(self):
        target, checked, text = "", 0, (ROOT / "Makefile").read_text()
        for line in code(ROOT / "Makefile"):
            name = re.match(r"([a-z-]+):", line)
            target = name.group(1) if name else target
            if not re.search(r"(XCODEBUILD|xcodebuild).*\stest\b|PERF_CLIPS=\d+ swift test", line) or not line.startswith("\t"):
                continue
            checked += 1
            with self.subTest(target):
                names = "heavy" if "XCODEBUILD_MOBILE" in line or "swift test" in line else "heavy screen"
                if target.endswith("-unlocked"):
                    self.assertIn("\tscripts/with-locks.sh %s -- $(MAKE) %s\n" % (names, target), text)
                else:
                    self.assertIn("scripts/with-locks.sh %s -- " % names, line)
                if "|| status=" in line and not target.endswith("-unlocked"):
                    self.assertIn("status -ne 75", line, "a busy lock must end the recipe before its next step")
        self.assertGreater(checked, 10)


if __name__ == "__main__":
    unittest.main()
