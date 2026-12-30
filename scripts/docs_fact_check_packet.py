#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Build a deterministic ground-truth packet for pre-release / pre-deploy docs fact-checking."""
from __future__ import annotations

import argparse
import pathlib
import re
import subprocess
import sys


def run_git(repo: pathlib.Path, *args: str) -> str:
    result = subprocess.run(
        ["git", "-C", str(repo), *args],
        check=False,
        capture_output=True,
        text=True,
    )
    return result.stdout.strip()


def latest_tag(repo: pathlib.Path) -> str:
    tag = run_git(repo, "describe", "--tags", "--abbrev=0", "--match", "v*")
    return tag or "HEAD~30"


def extract_settings(setting_file: pathlib.Path) -> list[tuple[str, str]]:
    text = setting_file.read_text(encoding="utf-8")
    pattern = re.compile(
        r"public\s+static\s+let\s+(\w+)\s*=\s*SettingKey(?:<[^>]+>)?\([^)]*?default:\s*([^\n)]+)",
        re.MULTILINE | re.DOTALL,
    )
    out: list[tuple[str, str]] = []
    for m in pattern.finditer(text):
        out.append((m.group(1), m.group(2).strip()))
    return out


def extract_pesto_yml_versions(yml_file: pathlib.Path) -> list[str]:
    lines = []
    for line in yml_file.read_text(encoding="utf-8").splitlines():
        if any(
            k in line
            for k in (
                "MARKETING_VERSION",
                "CURRENT_PROJECT_VERSION",
                "MACOSX_DEPLOYMENT_TARGET",
                "IPHONEOS_DEPLOYMENT_TARGET",
            )
        ):
            lines.append(line.strip())
    return lines


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--since", default="", help="Git tag/ref to diff from (default: latest v* tag)")
    args = parser.parse_args()

    repo = pathlib.Path(__file__).resolve().parent.parent
    website = repo.parent / "copypesto-website"
    since = args.since or latest_tag(repo)

    print(f"# Pesto Docs Fact-Check Packet (since `{since}`)\n")

    print("## Build & Platform Targets (`Pesto.yml`)")
    for line in extract_pesto_yml_versions(repo / "Pesto.yml"):
        print(f"- `{line}`")
    print()

    print("## ADRs Added or Modified Since Release")
    adrs = run_git(repo, "diff", "--name-only", f"{since}..HEAD", "--", "decisions/")
    for line in adrs.splitlines() or ["(none)"]:
        print(f"- `{line}`")
    print()

    print("## User-Facing Commits Since Release (`Sources/`)")
    commits = run_git(
        repo,
        "log",
        "--oneline",
        f"{since}..HEAD",
        "--",
        "Sources/ExtensionCore/",
        "Sources/Core/",
        "Sources/CoreNetworking/",
        "Sources/Features/",
        "Sources/Mobile/",
        "Sources/MobileShared/",
        "Sources/MobileKeyboard/",
        "Sources/MobileAutoFill/",
        "Sources/MobileShare/",
        "Sources/MobileWidget/",
        "Sources/Widget/",
    )
    for line in (commits.splitlines()[:60] or ["(none)"]):
        print(f"- {line}")
    print()

    setting_path = repo / "Sources/ExtensionCore/Runtime/Setting.swift"
    if not setting_path.exists():
        setting_path = repo / "Sources/Core/Runtime/Setting.swift"
    print(f"## Settings & Defaults (`{setting_path.relative_to(repo)}`)")
    for name, default in extract_settings(setting_path):
        print(f"- `{name}` = `{default}`")
    print()

    print("## Doc Targets to Audit")
    print("### App Repo (`copypesto`)")
    for rel in ["README.md", "docs/feature-reference.md", "SECURITY.md", "CHANGELOG.md"]:
        if (repo / rel).exists():
            print(f"- `{rel}`")
    for p in sorted((repo / "docs/guide").glob("*.md")):
        print(f"- `docs/guide/{p.name}`")

    if website.exists():
        print("\n### Website Repo (`copypesto-website`)")
        for rel in [
            "src/pages/index.astro",
            "src/pages/features.astro",
            "src/pages/compare.astro",
            "src/pages/iphone-and-ipad.astro",
            "src/pages/privacy.astro",
            "src/pages/security.astro",
            "src/pages/download/index.astro",
        ]:
            if (website / rel).exists():
                print(f"- `{rel}`")

    return 0


if __name__ == "__main__":
    sys.exit(main())
