# SPDX-License-Identifier: MIT
"""The App Store pictures reach the workflow whole, and only through a draft release."""
import os
import pathlib
import shutil
import subprocess
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).with_name("app-store-media.sh")
# Stands in for GitHub: a folder is the release, and a file in it says whether it is a draft.
GH = """#!/bin/bash
echo "$*" >> "$FAKE/calls"
case "$2" in
  view) [[ -f "$FAKE/draft" ]] && cat "$FAKE/draft" || exit 1 ;;
  create) echo true > "$FAKE/draft" ;;
  upload) cp "$4" "$5" "$FAKE/" ;;
  download) cp "$FAKE"/app-store-media.tar* "${@: -1}/" ;;
esac
"""


class AppStoreMediaTests(unittest.TestCase):
    def setUp(self):
        self.root = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root)
        for folder in ("bin", "fake", "scripts"):
            (self.root / folder).mkdir()
        shutil.copy(SCRIPT, self.root / "scripts")
        for name, text in {"gh": GH, "node": '#!/bin/bash\necho "$*" >> "$FAKE/checks"\nexit "${NODE_STATUS:-0}"\n'}.items():
            (self.root / "bin" / name).write_text(text)
            (self.root / "bin" / name).chmod(0o755)
        self.store = self.root / ".build/app-store"
        self.picture = self.store / "framed/iphone/1.png"
        self.video = self.store / "previews/pesto-preview-ipad.mp4"
        self.motion = self.store / "motion/header.mp4"
        for file in (self.picture, self.video, self.motion):
            file.parent.mkdir(parents=True)
            file.write_bytes(file.name.encode())

    def run_script(self, mode, **env):
        return subprocess.run(
            ["bash", "scripts/app-store-media.sh", mode], cwd=self.root, capture_output=True, text=True,
            env={"PATH": f"{self.root}/bin:{os.environ['PATH']}", "FAKE": str(self.root / "fake"), **env})

    def calls(self):
        file = self.root / "fake/calls"
        return file.read_text() if file.exists() else ""

    def test_what_is_sent_is_what_arrives(self):
        self.assertEqual(self.run_script("send").returncode, 0)
        self.assertIn("--draft", self.calls())
        self.picture.write_bytes(b"old")
        (self.store / "framed/iphone/9.png").write_bytes(b"left over")
        result = self.run_script("fetch")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.picture.read_bytes(), b"1.png")
        self.assertEqual(self.video.read_bytes(), b"pesto-preview-ipad.mp4")
        self.assertEqual(self.motion.read_bytes(), b"header.mp4")
        self.assertFalse((self.store / "framed/iphone/9.png").exists())

    def test_a_second_send_keeps_the_draft(self):
        self.run_script("send")
        self.run_script("send")
        self.assertEqual(self.calls().count("release create"), 1)

    def test_nothing_goes_to_a_public_release(self):
        (self.root / "fake/draft").write_text("false\n")
        self.assertEqual(self.run_script("send").returncode, 1)
        self.assertNotIn("upload", self.calls())

    def test_files_that_fail_apples_limits_are_not_sent(self):
        self.assertNotEqual(self.run_script("send", NODE_STATUS="1").returncode, 0)
        self.assertEqual(self.calls(), "")

    def test_a_damaged_download_stops_the_workflow(self):
        self.run_script("send")
        with (self.root / "fake/app-store-media.tar").open("ab") as file:
            file.write(b"x")
        self.assertNotEqual(self.run_script("fetch").returncode, 0)


if __name__ == "__main__":
    unittest.main()
