# SPDX-License-Identifier: MIT
import os
import pathlib
import subprocess
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parent / "select-xcode.sh"


class SelectXcodeTests(unittest.TestCase):
    def select(self, folder, **environment):
        for name in ("sudo", "xcodebuild"):
            stand_in = folder / name
            stand_in.write_text("#!/bin/sh\n")
            stand_in.chmod(0o755)
        clean = {key: value for key, value in os.environ.items() if key != "GITHUB_ENV"}
        return subprocess.run(
            [SCRIPT], env=clean | {"PATH": f"{folder}:{os.environ['PATH']}"} | environment,
            capture_output=True, text=True, check=True,
        ).stdout.splitlines()[0]

    def test_whenARunnerSelectsAnXcode_thenLaterStepsBuildWithTheSameOne(self):
        with tempfile.TemporaryDirectory() as name:
            folder = pathlib.Path(name)
            later = folder / "github-env"
            later.write_text("EARLIER=1\n")
            chosen = self.select(folder, GITHUB_ENV=str(later))
            self.assertEqual(later.read_text(), f"EARLIER=1\nDEVELOPER_DIR={chosen}/Contents/Developer\n")

    def test_whenRunOutsideGitHub_thenItOnlySelects(self):
        with tempfile.TemporaryDirectory() as name:
            self.assertTrue(self.select(pathlib.Path(name)).endswith(".app"))


if __name__ == "__main__":
    unittest.main()
