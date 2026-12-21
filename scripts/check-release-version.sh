#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Verifies that Pesto.yml target versions match for a platform and (for macOS) that CURRENT_PROJECT_VERSION
# strictly exceeds the highest sparkle:version in the live appcast.
set -euo pipefail

exec python3 - "$@" <<'PY'
from __future__ import annotations
import argparse
import re
import sys
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

SPARKLE_NS = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
SEMVER_RE = re.compile(r"^\d+\.\d+\.\d+$")


def parse_targets(spec_text: str) -> dict[str, dict[str, str]]:
    in_targets = False
    current_target: str | None = None
    targets: dict[str, dict[str, str]] = {}
    for line in spec_text.splitlines():
        if line == "targets:":
            in_targets = True
            continue
        if in_targets and line and not line.startswith(" "):
            break
        if not in_targets:
            continue
        m_target = re.match(r"^  ([A-Za-z0-9_]+):\s*$", line)
        if m_target:
            current_target = m_target.group(1)
            targets[current_target] = {}
            continue
        if current_target is None:
            continue
        for key in ("platform", "MARKETING_VERSION", "CURRENT_PROJECT_VERSION"):
            m_val = re.match(rf'^\s+{key}:\s*"?([^"#\s]+)"?', line)
            if m_val:
                targets[current_target][key] = m_val.group(1)
    return targets


def highest_appcast_build(xml_text: str) -> int:
    root = ET.fromstring(xml_text)
    versions: list[int] = []
    for elem in root.iter():
        if elem.tag == f"{SPARKLE_NS}version" and elem.text and elem.text.strip().isdigit():
            versions.append(int(elem.text.strip()))
        attr_ver = elem.attrib.get(f"{SPARKLE_NS}version")
        if attr_ver and attr_ver.strip().isdigit():
            versions.append(int(attr_ver.strip()))
    return max(versions, default=0)


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate Pesto release versions.")
    parser.add_argument("--platform", choices=["macos", "ios"], default="macos")
    parser.add_argument("--spec", default="Pesto.yml")
    parser.add_argument("--appcast-url", default="https://copypesto.net/appcast.xml")
    parser.add_argument("--appcast-file", default="")
    parser.add_argument("--skip-appcast", action="store_true")
    parser.add_argument("--build-override", default="")
    args = parser.parse_args()

    wanted_platform = "macOS" if args.platform == "macos" else "iOS"
    spec_path = Path(args.spec)
    if not spec_path.is_file():
        print(f"check-release-version: spec not found: {spec_path}", file=sys.stderr)
        return 1

    targets = parse_targets(spec_path.read_text(encoding="utf-8"))
    versioned = {
        name: info
        for name, info in targets.items()
        if info.get("platform") == wanted_platform
        and ("MARKETING_VERSION" in info or "CURRENT_PROJECT_VERSION" in info)
    }
    if not versioned:
        print(f"check-release-version: no versioned {wanted_platform} targets found in {spec_path}", file=sys.stderr)
        return 1

    marketing_versions: set[str] = set()
    build_versions: set[str] = set()
    for name, info in versioned.items():
        mv = info.get("MARKETING_VERSION", "")
        bv = info.get("CURRENT_PROJECT_VERSION", "")
        if not SEMVER_RE.match(mv):
            print(f"check-release-version: {name} has invalid MARKETING_VERSION '{mv}'", file=sys.stderr)
            return 1
        if not bv.isdigit() or int(bv) <= 0:
            print(f"check-release-version: {name} has invalid CURRENT_PROJECT_VERSION '{bv}'", file=sys.stderr)
            return 1
        marketing_versions.add(mv)
        build_versions.add(bv)

    if len(marketing_versions) != 1:
        details = ", ".join(f"{n}={i.get('MARKETING_VERSION')}" for n, i in sorted(versioned.items()))
        print(f"check-release-version: mismatched {wanted_platform} MARKETING_VERSION: {details}", file=sys.stderr)
        return 1
    if len(build_versions) != 1:
        details = ", ".join(f"{n}={i.get('CURRENT_PROJECT_VERSION')}" for n, i in sorted(versioned.items()))
        print(f"check-release-version: mismatched {wanted_platform} CURRENT_PROJECT_VERSION: {details}", file=sys.stderr)
        return 1

    marketing = next(iter(marketing_versions))
    spec_build = int(next(iter(build_versions)))
    effective_build = spec_build

    if args.build_override:
        if not args.build_override.isdigit() or int(args.build_override) <= 0:
            print(f"check-release-version: invalid build override '{args.build_override}'", file=sys.stderr)
            return 1
        effective_build = int(args.build_override)
        if effective_build < spec_build:
            print(
                f"check-release-version: build override {effective_build} is lower than spec build {spec_build}",
                file=sys.stderr,
            )
            return 1

    if args.platform == "macos" and not args.skip_appcast:
        if args.appcast_file:
            xml_text = Path(args.appcast_file).read_text(encoding="utf-8")
        else:
            req = urllib.request.Request(args.appcast_url, headers={"User-Agent": "PestoReleaseCheck/1.0"})
            with urllib.request.urlopen(req, timeout=15) as resp:
                xml_text = resp.read().decode("utf-8")
        live_build = highest_appcast_build(xml_text)
        if live_build <= 0:
            print("check-release-version: appcast contained no valid <sparkle:version> build number", file=sys.stderr)
            return 1
        if effective_build <= live_build:
            print(
                f"check-release-version: macOS build {effective_build} ({marketing}) must be greater than live appcast build {live_build}",
                file=sys.stderr,
            )
            return 1
        print(f"release version ok: {wanted_platform} {marketing} (build {effective_build} > live {live_build})")
        return 0

    print(f"release version ok: {wanted_platform} {marketing} (build {effective_build}, {len(versioned)} targets)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
PY
