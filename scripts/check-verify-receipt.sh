#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Verifies that the full verification gate (make verify) passed on the exact tree being released.
# Matching on HEAD^{tree} (with a clean working tree) means a PR branch that passed make verify and was
# squash-merged onto main without content changes keeps its valid proof without needing a second 1-hour run.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(dirname "$SCRIPT_DIR")"
RECEIPT_PATH=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo)
      REPO_DIR="$2"
      shift 2
      ;;
    --receipt)
      RECEIPT_PATH="$2"
      shift 2
      ;;
    *)
      echo "usage: $0 [--repo <dir>] [--receipt <file>]" >&2
      exit 2
      ;;
  esac
done

cd "$REPO_DIR"
[[ -z "$RECEIPT_PATH" ]] && RECEIPT_PATH="$REPO_DIR/.build/verify-receipt.json"

if [[ "${PESTO_SKIP_VERIFY_RECEIPT:-}" == "1" ]]; then
  echo "warning: PESTO_SKIP_VERIFY_RECEIPT=1 set; skipping full-gate verification receipt check." >&2
  exit 0
fi

if [[ -n "$(git status --porcelain -uno)" ]]; then
  echo "error: working tree has uncommitted changes. Commit all changes and run 'make verify' before releasing." >&2
  exit 1
fi

CURRENT_TREE="$(git rev-parse 'HEAD^{tree}')"
CURRENT_COMMIT="$(git rev-parse HEAD)"

RECEIPT_JSON=""
if [[ -f "$RECEIPT_PATH" ]]; then
  RECEIPT_JSON="$(cat "$RECEIPT_PATH")"
fi

NOTE_JSON="$(git notes --ref=verify show HEAD 2>/dev/null || true)"
NOTE_SOURCE="git note (refs/notes/verify)"
if [[ -z "$NOTE_JSON" ]]; then
  while IFS= read -r ancestor; do
    [[ -z "$ancestor" || "$ancestor" == "$CURRENT_COMMIT" ]] && continue
    cand="$(git notes --ref=verify show "$ancestor" 2>/dev/null || true)"
    if [[ -n "$cand" ]]; then
      NOTE_JSON="$cand"
      NOTE_SOURCE="git note (refs/notes/verify@${ancestor:0:12})"
      break
    fi
  done < <(git rev-list -n 10 HEAD 2>/dev/null || true)
fi

python3 - "$CURRENT_TREE" "$CURRENT_COMMIT" "$RECEIPT_JSON" "$NOTE_JSON" "$NOTE_SOURCE" "$SCRIPT_DIR" <<'PY'
import json
import re
import subprocess
import sys

current_tree, current_commit, file_raw, note_raw, note_source, script_dir = sys.argv[1:7]

candidates = []
for source, raw in [("receipt file (.build/verify-receipt.json)", file_raw), (note_source, note_raw)]:
    if not raw.strip():
        continue
    try:
        candidates.append((source, json.loads(raw)))
    except Exception:
        continue

if not candidates:
    print(
        "error: no full-gate verification receipt found (.build/verify-receipt.json or refs/notes/verify).\n"
        "       Run 'make verify' or 'make verify-local' on this commit before building a release.",
        file=sys.stderr,
    )
    sys.exit(1)

VERSION_ONLY_RE = re.compile(
    r'^[+-]\s*(?:MARKETING_VERSION|CURRENT_PROJECT_VERSION):\s*"?[0-9]+(?:\.[0-9]+)*"?\s*$'
)

def is_version_only_pesto_yml(rec_commit, head_commit):
    diff_proc = subprocess.run(
        ["git", "diff", "-U0", rec_commit, head_commit, "--", "Pesto.yml"],
        capture_output=True,
        text=True,
    )
    if diff_proc.returncode != 0:
        return False
    changed_lines = [
        line for line in diff_proc.stdout.splitlines()
        if (line.startswith("+") or line.startswith("-"))
        and not line.startswith("+++") and not line.startswith("---")
    ]
    plus_count = sum(1 for line in changed_lines if line.startswith("+"))
    minus_count = sum(1 for line in changed_lines if line.startswith("-"))
    return (
        bool(changed_lines)
        and plus_count == minus_count
        and all(VERSION_ONLY_RE.match(line) for line in changed_lines)
    )

reasons = []
for source, data in candidates:
    if data.get("result") != "PASS":
        reasons.append(f"{source}: result is {data.get('result')!r}, expected 'PASS'")
        continue
    if data.get("scoped"):
        reasons.append(f"{source}: gate ran with --scoped; release requires full 'make verify' or 'make verify-local'")
        continue
    if not data.get("full_gate") and not data.get("local_gate"):
        reasons.append(f"{source}: gate ran with --fast or --no-ui; release requires full 'make verify' or 'make verify-local'")
        continue
    if data.get("reconciled"):
        if not str(data.get("reconciled_from") or "").strip() or not str(data.get("rerun_stamp") or "").strip():
            reasons.append(f"{source}: reconciled receipt is missing reconciled_from or rerun_stamp")
            continue
    if data.get("carried"):
        delta = subprocess.run(
            [sys.executable, f"{script_dir}/verify_delta.py", "check", "--receipt", json.dumps(data)],
            capture_output=True,
            text=True,
        )
        if delta.returncode != 0:
            why = (delta.stdout or delta.stderr).strip().splitlines()
            reasons.append(f"{source}: {why[-1] if why else 'its carried steps could not be checked'}")
            continue
    if data.get("dirty"):
        reasons.append(f"{source}: gate ran on a dirty working tree; release requires a clean tree")
        continue
    recorded_tree = data.get("tree", "")
    if recorded_tree != current_tree:
        rec_commit = data.get("commit", "")
        if not rec_commit or rec_commit == current_commit:
            reasons.append(
                f"{source}: recorded tree {recorded_tree[:12]} does not match HEAD^{{tree}} {current_tree[:12]}"
            )
            continue
        proc = subprocess.run(
            [
                "git",
                "diff",
                "--name-only",
                rec_commit,
                current_commit,
                "--",
                "Sources",
                "Tests",
                "Package.swift",
                "Package.resolved",
                "Pesto.yml",
                "Pesto.resolved",
                "scripts",
                "Makefile",
            ],
            capture_output=True,
            text=True,
        )
        if proc.returncode != 0:
            reasons.append(
                f"{source}: unable to diff recorded commit {rec_commit[:12]} against HEAD ({proc.stderr.strip()})"
            )
            continue
        changed_files = [f for f in proc.stdout.strip().splitlines() if f]
        if changed_files:
            if changed_files == ["Pesto.yml"] and is_version_only_pesto_yml(rec_commit, current_commit):
                pass
            else:
                preview = ", ".join(changed_files[:3])
                reasons.append(
                    f"{source}: code or build configuration changed since verified commit {rec_commit[:12]}: {preview}"
                )
                continue
    print(
        f"✓ Release verify receipt valid ({source}): "
        f"run={data.get('run', '?')} timestamp={data.get('timestamp', '?')} "
        f"tree={current_tree[:12]} commit={data.get('commit', current_commit)[:12]}"
    )
    sys.exit(0)

print("error: full-gate verification receipt does not match the current release tree:", file=sys.stderr)
for r in reasons:
    print(f"  - {r}", file=sys.stderr)
print("  Run 'make verify' or 'make verify-local' on the clean release tree before packaging a release.", file=sys.stderr)
sys.exit(1)
PY
