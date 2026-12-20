# SPDX-License-Identifier: MIT
from __future__ import annotations
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "check-release-version.sh"

SAMPLE_SPEC = """name: Pesto
targets:
  Pesto:
    platform: macOS
    settings:
      base:
        MARKETING_VERSION: "1.13.0"
        CURRENT_PROJECT_VERSION: "15"
  PestoControls:
    platform: macOS
    settings:
      base:
        MARKETING_VERSION: "1.13.0"
        CURRENT_PROJECT_VERSION: "15"
  PestoMobile:
    platform: iOS
    settings:
      base:
        MARKETING_VERSION: "1.13.0"
        CURRENT_PROJECT_VERSION: "21"
  PestoKeyboard:
    platform: iOS
    settings:
      base:
        MARKETING_VERSION: "1.13.0"
        CURRENT_PROJECT_VERSION: "21"
"""

SAMPLE_APPCAST = """<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <item>
      <sparkle:version>14</sparkle:version>
      <enclosure url="https://example.com/Pesto-1.12.0.dmg" sparkle:version="14" />
    </item>
  </channel>
</rss>
"""


class CheckReleaseVersionTests(unittest.TestCase):
    def _run(self, spec_text: str, appcast_text: str | None, *extra_args: str) -> subprocess.CompletedProcess[str]:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            spec = tmp_path / "Pesto.yml"
            spec.write_text(spec_text, encoding="utf-8")
            cmd = ["bash", str(SCRIPT), "--spec", str(spec), *extra_args]
            if appcast_text is not None:
                appcast = tmp_path / "appcast.xml"
                appcast.write_text(appcast_text, encoding="utf-8")
                cmd += ["--appcast-file", str(appcast)]
            return subprocess.run(cmd, capture_output=True, text=True, check=False)

    def test_when_macos_versions_match_and_exceed_appcast_then_succeeds(self) -> None:
        res = self._run(SAMPLE_SPEC, SAMPLE_APPCAST, "--platform", "macos")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("build 15 > live 14", res.stdout)

    def test_when_macos_build_does_not_exceed_appcast_then_fails(self) -> None:
        older = SAMPLE_SPEC.replace('CURRENT_PROJECT_VERSION: "15"', 'CURRENT_PROJECT_VERSION: "14"')
        res = self._run(older, SAMPLE_APPCAST, "--platform", "macos")
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("must be greater than live appcast build 14", res.stderr)

    def test_when_macos_targets_disagree_on_version_then_fails(self) -> None:
        mismatched = SAMPLE_SPEC.replace(
            'CURRENT_PROJECT_VERSION: "15"', 'CURRENT_PROJECT_VERSION: "14"', 1
        )
        res = self._run(mismatched, SAMPLE_APPCAST, "--platform", "macos")
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("mismatched macOS CURRENT_PROJECT_VERSION", res.stderr)

    def test_when_ios_targets_match_and_override_is_valid_then_succeeds(self) -> None:
        res = self._run(SAMPLE_SPEC, None, "--platform", "ios", "--skip-appcast", "--build-override", "22")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("iOS 1.13.0 (build 22", res.stdout)

    def test_when_ios_override_is_lower_than_spec_then_fails(self) -> None:
        res = self._run(SAMPLE_SPEC, None, "--platform", "ios", "--skip-appcast", "--build-override", "19")
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("lower than spec build 21", res.stderr)

    def test_when_real_repo_spec_checked_then_macos_and_ios_targets_agree(self) -> None:
        repo_spec = Path(__file__).resolve().parent.parent / "Pesto.yml"
        for platform in ("macos", "ios"):
            res = subprocess.run(
                ["bash", str(SCRIPT), "--spec", str(repo_spec), "--platform", platform, "--skip-appcast"],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(res.returncode, 0, f"{platform}: {res.stderr}")


if __name__ == "__main__":
    unittest.main()
