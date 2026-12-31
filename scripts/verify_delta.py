#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Which steps of the full gate a change can affect, for `scripts/verify.sh --since-pass`.

    verify_delta.py plan  --base <commit> [--head <commit>] [--repo <dir>]
    verify_delta.py find-base [--repo <dir>]
    verify_delta.py check --receipt <json> [--repo <dir>]
    verify_delta.py origin --meta <run-meta.json>

`plan` prints the steps to run and the steps whose result may be carried over from the full gate that passed on
<commit>. A step is carried only when every changed file is known not to reach it; a file no rule names runs
everything. `find-base` prints the newest ancestor that a whole gate passed on (a git note under refs/notes/verify).
`check` re-derives a receipt's carried steps, so a release never trusts the list the receipt states. `origin` prints the
commit and steps a run carried ("-" for none) and when its oldest result ran, for a run that resumes it.
"""
import argparse
from datetime import datetime, timedelta, timezone
import json
import pathlib
import subprocess
import sys

ALWAYS = ["lint", "build", "release", "core"]
MAC = ["memory", "memory_pictures", "shelf_bench", "first_open", "hosted"]
MOBILE = ["mobile"]
STEPS = ALWAYS + MAC + MOBILE

# Prefixes are what Pesto.yml compiles into each side. The scans that read other folders run in the Core step, which is
# never carried. Anything shared (Core, ExtensionCore, Shared, Widget, Resources, build files, scripts) is in no rule.
RULES = [
    (("Sources/Mobile/", "Sources/MobileAutoFill/", "Sources/MobileCoreFramework/",
      "Sources/MobileExtensionCoreFramework/", "Sources/MobileKeyboard/", "Sources/MobileShare/",
      "Sources/MobileShared/", "Sources/MobileUIFramework/", "Sources/MobileWidget/",
      "Tests/PestoMobileTests/", "Tests/PestoMobileUITests/"), MOBILE),
    (("Sources/App/", "Sources/CLI/", "Sources/Controls/", "Sources/Features/", "Sources/ImageDecoder/",
      "Sources/MediaHelper/"), MAC),
    (("Tests/PestoTests/", "Tests/PestoUITests/", "Tests/PestoSnapshotTests/"), ["hosted"]),
    (("Tests/PestoCoreTests/Sync/", "Tests/PestoCoreTests/Support/", "Tests/PestoCoreTests/Fixtures/"), MOBILE),
    (("Tests/PestoCoreTests/", "Tests/PestoRegressionTests/", "docs/", "decisions/"), []),
]
# Xcode, macOS and the simulators change under an old result, so it proves nothing for long.
MAX_AGE = timedelta(days=14)
ROOT_DOCUMENTS = {"AGENTS.md", "CHANGELOG.md", "CLAUDE.md", "CONTRIBUTING.md", "README.md"}


def steps_reached(path):
    if path in ROOT_DOCUMENTS or (path.startswith("Sources/") and pathlib.PurePosixPath(path).name == "CLAUDE.md"):
        return []
    if path.endswith((".entitlements", ".plist", ".xcprivacy")):
        return MAC + MOBILE
    for prefixes, steps in RULES:
        if path.startswith(prefixes):
            return steps
    return MAC + MOBILE


def plan(changed_files):
    causes = {}
    for path in changed_files:
        for step in steps_reached(path):
            causes.setdefault(step, path)
    run = [step for step in STEPS if step in ALWAYS or step in causes]
    return {"run": run, "carried": [step for step in STEPS if step not in run], "causes": causes}


def git(repo, *arguments):
    return subprocess.run(["git", *arguments], cwd=repo, capture_output=True, text=True, check=False)


def changed_files(repo, base, head):
    # --no-renames lists a moved file under both its names, so leaving a folder counts for that folder too.
    diff = git(repo, "diff", "--name-only", "--no-renames", "-z", base, head)
    if diff.returncode != 0:
        raise ValueError(f"cannot compare {base[:12]} with {head[:12]}: {diff.stderr.strip()}")
    return [path for path in diff.stdout.split("\0") if path]


def full_pass(repo, commit):
    """The note of a whole gate that passed on `commit`; None for a partial, dirty or carried one."""
    note = git(repo, "notes", "--ref=verify", "show", commit)
    if note.returncode != 0:
        return None
    try:
        receipt = json.loads(note.stdout)
    except ValueError:
        return None
    tree = git(repo, "rev-parse", f"{commit}^{{tree}}").stdout.strip()
    whole = receipt.get("result") == "PASS" and receipt.get("full_gate") is True
    partial = any(receipt.get(key) for key in ("scoped", "dirty", "carried"))
    return receipt if whole and not partial and receipt.get("tree") == tree else None


def results_from(receipt):
    """When the oldest result in a receipt was measured: a resumed or reconciled gate is written later than it ran."""
    return receipt.get("results_from") if "results_from" in receipt else receipt.get("timestamp")


def is_recent(receipt, now):
    try:
        passed = datetime.strptime(results_from(receipt) or "", "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    except ValueError:
        return False
    return now - passed <= MAX_AGE


def find_base(repo, depth=200, now=None):
    for commit in git(repo, "rev-list", "-n", str(depth), "HEAD").stdout.split():
        receipt = full_pass(repo, commit)
        if receipt and is_recent(receipt, now or datetime.now(timezone.utc)):
            return commit
    return None


def check(repo, receipt):
    """Why a receipt with carried steps cannot be trusted, or None when it can."""
    carried = receipt.get("carried") or {}
    base, steps, commit = carried.get("commit"), carried.get("steps"), receipt.get("commit")
    if not base or not commit or not isinstance(steps, list):
        return "the carried steps do not say which gate they come from"
    earlier = full_pass(repo, base)
    if not earlier:
        return f"no whole gate passed on {base[:12]}, which it carries steps from"
    try:
        ran = datetime.strptime(receipt.get("timestamp") or "", "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    except ValueError:
        return "the receipt does not say when it ran"
    if not is_recent(earlier, ran):
        return f"the gate on {base[:12]} is more than {MAX_AGE.days} days older"
    try:
        allowed = plan(changed_files(repo, base, commit))["carried"]
    except ValueError as error:
        return str(error)
    stale = [step for step in steps if step not in allowed]
    return f"changes since {base[:12]} reach carried steps: {', '.join(stale)}" if stale else None


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=["plan", "find-base", "check", "origin"])
    parser.add_argument("--repo", default=".")
    parser.add_argument("--base")
    parser.add_argument("--head", default="HEAD")
    parser.add_argument("--receipt")
    parser.add_argument("--meta")
    args = parser.parse_args(argv)

    if args.command == "find-base":
        base = find_base(args.repo)
        if not base:
            print(f"no whole gate passed on an ancestor in the last {MAX_AGE.days} days (refs/notes/verify)", file=sys.stderr)
            return 1
        print(base)
        return 0
    if args.command == "origin":
        meta = json.loads(pathlib.Path(args.meta).read_text())
        carried = meta.get("carried") or {}
        print("\t".join([carried.get("commit") or "-", " ".join(carried.get("steps") or []) or "-", results_from(meta) or ""]))
        return 0
    if args.command == "check":
        reason = check(args.repo, json.loads(args.receipt or "{}"))
        if reason:
            print(reason)
        return 1 if reason else 0
    if not args.base:
        parser.error("plan needs --base")
    if not full_pass(args.repo, args.base):
        print(f"no whole gate passed on {args.base}", file=sys.stderr)
        return 1
    try:
        print(json.dumps(plan(changed_files(args.repo, args.base, args.head)), indent=2))
    except ValueError as error:
        print(error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
