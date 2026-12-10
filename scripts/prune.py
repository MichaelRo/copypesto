# SPDX-License-Identifier: MIT
"""List, and with --apply delete, what old work leaves on disk: worktrees that are merged, clean and idle,
build folders nobody has written to, old gate runs and DerivedData of projects that are gone.
Branches are never deleted."""

import argparse
import fnmatch
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass, field

DAY = 86400
IDLE_DAYS = 2
STALE_DAYS = 7
KEPT_RUNS = 3
RUN_FOLDERS = ("verify", "ui-screenshots")
DEPENDENCIES = ("checkouts", "repositories", "artifacts", "SourcePackages")
RUN_NAME = re.compile(r"\d{8}-\d{6}")
RELEASES = ("*.xcarchive", "*.dmg", "*.ipa")
DISPOSABLE = (".build", "build", "DerivedData", ".swiftpm", "node_modules", "__pycache__", "*.xcodeproj",
              ".DS_Store", "default.profraw", ".claude/launch.json", ".claude/scratch", ".claude/settings.local.json")


@dataclass
class Settings:
    repo: str
    current: str
    derived_data: str
    main_ref: str
    merged_heads: dict
    is_busy: object
    now: float
    home: str


@dataclass
class Item:
    kind: str
    path: str


@dataclass
class Plan:
    items: list = field(default_factory=list)
    held: list = field(default_factory=list)


def git(cwd, *args):
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env["GIT_OPTIONAL_LOCKS"] = "0"
    return subprocess.run(["git", *args], cwd=cwd, env=env, capture_output=True, text=True)


def inside(path, folder):
    return path == folder or path.startswith(folder + os.sep)


def written_since(path, cutoff):
    try:
        if os.lstat(path).st_mtime > cutoff:
            return True
        with os.scandir(path) as entries:
            for entry in entries:
                if entry.is_dir(follow_symlinks=False):
                    if written_since(entry.path, cutoff):
                        return True
                elif entry.stat(follow_symlinks=False).st_mtime > cutoff:
                    return True
    except NotADirectoryError:
        return False
    except OSError:
        return True
    return False


def holds_release(folder):
    size_check = os.sep + os.path.join(".build", "size")
    for here, folders, files in os.walk(folder):
        if here.endswith(size_check):
            folders[:] = []
            continue
        folders[:] = [name for name in folders if name not in DEPENDENCIES]
        for name in folders + files:
            if any(fnmatch.fnmatch(name, pattern) for pattern in RELEASES):
                return os.path.join(here, name)
        if os.path.relpath(here, folder).count(os.sep) >= 3:
            folders[:] = []
    return None


def disposable(ignored):
    path = ignored.rstrip("/")
    parts = path.split("/")
    for pattern in DISPOSABLE:
        if "/" in pattern:
            if inside(path, pattern):
                return True
        elif any(fnmatch.fnmatch(part, pattern) for part in parts):
            return True
    return False


def worktrees(repo):
    found = []
    for block in git(repo, "worktree", "list", "--porcelain").stdout.strip().split("\n\n"):
        entry = dict(line.partition(" ")[::2] for line in block.split("\n"))
        found.append(entry)
    return found


def is_merged(settings, head, branch):
    def contains(commit):
        return git(settings.repo, "merge-base", "--is-ancestor", head, commit).returncode == 0

    if contains(settings.main_ref):
        return True
    if branch:
        return any(contains(commit) for commit in settings.merged_heads.get(branch, []))
    return any(head in commits for commits in settings.merged_heads.values())


def blocker(settings, path):
    status = git(path, "status", "--porcelain", "--ignored")
    if status.returncode:
        return "git cannot read it"
    lines = status.stdout.splitlines()
    if any(not line.startswith("!!") for line in lines):
        return "uncommitted or untracked files"
    others = [line[3:] for line in lines if not disposable(line[3:])]
    if others:
        return "ignored files that are not build output: " + ", ".join(others[:3])
    release = holds_release(path)
    if release:
        return "holds a release: " + os.path.relpath(release, path)
    return None


def idle(settings, path):
    cutoff = settings.now - IDLE_DAYS * DAY
    private = git(path, "rev-parse", "--absolute-git-dir").stdout.strip()
    records = (os.path.join(private, name) for name in ("HEAD", "index", os.path.join("logs", "HEAD")))
    if any(os.path.exists(record) and os.path.getmtime(record) > cutoff for record in records):
        return False
    return not written_since(path, cutoff)


def plan_worktrees(settings, plan):
    entries = worktrees(settings.repo)
    paths = [entry["worktree"] for entry in entries]
    for entry in entries[1:]:
        path = entry["worktree"]
        if "locked" in entry or not os.path.isdir(path) or inside(settings.current, path):
            continue
        if any(other != path and inside(other, path) for other in paths):
            continue
        branch = entry.get("branch", "").replace("refs/heads/", "")
        if not is_merged(settings, entry["HEAD"], branch) or settings.is_busy(path) or not idle(settings, path):
            continue
        reason = blocker(settings, path)
        if reason:
            plan.held.append(f"{path}: {reason}")
        else:
            plan.items.append(Item("worktree", path))
    return paths


def subfolders(folder):
    if not os.path.isdir(folder):
        return []
    with os.scandir(folder) as entries:
        return sorted(entry.path for entry in entries if entry.is_dir(follow_symlinks=False))


def plan_stale(settings, plan, folder):
    if written_since(folder, settings.now - STALE_DAYS * DAY) or settings.is_busy(folder):
        return
    release = holds_release(folder)
    if release:
        plan.held.append(f"{folder}: holds a release: {os.path.relpath(release, folder)}")
    else:
        plan.items.append(Item("build", folder))


def plan_builds(settings, plan, checkouts):
    removed = [item.path for item in plan.items if item.kind == "worktree"]
    for checkout in checkouts:
        if checkout in removed:
            continue
        for folder in subfolders(os.path.join(checkout, ".build")):
            name = os.path.basename(folder)
            if name in RUN_FOLDERS:
                children = subfolders(folder)
                runs = [child for child in children if RUN_NAME.fullmatch(os.path.basename(child))]
                plan.items += [Item("run", run) for run in runs[:-KEPT_RUNS]]
                for other in children:
                    if other not in runs:
                        plan_stale(settings, plan, other)
            elif name not in DEPENDENCIES:
                plan_stale(settings, plan, folder)


def plan_derived_data(settings, plan):
    removed = [item.path for item in plan.items if item.kind == "worktree"]
    for folder in subfolders(settings.derived_data):
        if not os.path.basename(folder).startswith("Pesto-"):
            continue
        try:
            with open(os.path.join(folder, "info.plist"), "rb") as handle:
                workspace = plistlib.load(handle)["WorkspacePath"]
        except (OSError, KeyError, plistlib.InvalidFileException):
            continue
        # A path outside these could be on a disk that is only unplugged.
        if not (inside(workspace, settings.home) or inside(workspace, "/private/tmp")):
            continue
        if not os.path.exists(workspace) or any(inside(workspace, path) for path in removed):
            plan.items.append(Item("derived", folder))


def plan(settings):
    result = Plan()
    checkouts = plan_worktrees(settings, result)
    plan_builds(settings, result, [path for path in checkouts if os.path.isdir(path)])
    plan_derived_data(settings, result)
    return result


def apply(planned, repo):
    failures = []
    for item in planned.items:
        if item.kind == "worktree":
            done = git(repo, "worktree", "remove", item.path)
            if done.returncode:
                failures.append(f"{item.path}: {done.stderr.strip()}")
            continue
        try:
            shutil.rmtree(item.path)
        except OSError as error:
            failures.append(f"{item.path}: {error}")
    return failures


def paths_in_use():
    """Every path a process runs in or from, or None when that cannot be read."""
    try:
        open_files = subprocess.run(["lsof", "-d", "cwd,txt", "-Fn"], capture_output=True, text=True).stdout
        commands = subprocess.run(["ps", "-axo", "command"], capture_output=True, text=True).stdout
    except OSError:
        return None
    paths = [line[1:] for line in open_files.splitlines() if line.startswith("n/")]
    return (paths, commands) if paths else None


def merged_pull_requests(repo):
    try:
        done = subprocess.run(["gh", "pr", "list", "--state", "merged", "--limit", "1000", "--json",
                               "headRefName,headRefOid"], cwd=repo, capture_output=True, text=True)
        listed = json.loads(done.stdout) if done.returncode == 0 else None
    except (OSError, ValueError):
        listed = None
    if listed is None:
        print("gh did not answer, so only worktrees already in main count as merged.")
        return {}
    heads = {}
    for pull in listed:
        heads.setdefault(pull["headRefName"], []).append(pull["headRefOid"])
    return heads


def gigabytes(path):
    done = subprocess.run(["du", "-sk", path], capture_output=True, text=True)
    return int(done.stdout.split()[0]) / 1048576 if done.stdout else 0.0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true", help="delete what is listed")
    arguments = parser.parse_args()

    current = git(os.getcwd(), "rev-parse", "--show-toplevel").stdout.strip()
    repo = worktrees(current)[0]["worktree"]
    git(repo, "fetch", "-q", "origin", "main")
    used = paths_in_use()
    if used is None:
        print("Cannot tell what is in use (lsof), so nothing was looked at.", file=sys.stderr)
        return 1
    open_paths, commands = used
    home = os.path.expanduser("~")
    planned = plan(Settings(
        repo=repo, current=current,
        derived_data=os.path.join(home, "Library", "Developer", "Xcode", "DerivedData"),
        main_ref="origin/main", merged_heads=merged_pull_requests(repo),
        is_busy=lambda path: any(inside(used_path, path) for used_path in open_paths) or path + os.sep in commands,
        now=time.time(), home=home))

    titles = {"worktree": "Worktrees (merged, clean, idle; branches stay)",
              "build": f"Build folders untouched for {STALE_DAYS} days",
              "run": f"Gate runs and screenshots beyond the newest {KEPT_RUNS}",
              "derived": "DerivedData of projects that are gone"}
    total = 0.0
    for kind, title in titles.items():
        items = [item for item in planned.items if item.kind == kind]
        if not items:
            continue
        sizes = [gigabytes(item.path) for item in items]
        total += sum(sizes)
        print(f"\n{title}: {len(items)}, {sum(sizes):.1f} GB")
        rows = {}
        for item, size in zip(items, sizes):
            row = os.path.dirname(item.path) if kind in ("run", "derived") else item.path
            count, together = rows.get(row, (0, 0.0))
            rows[row] = (count + 1, together + size)
        for row, (count, size) in sorted(rows.items(), key=lambda entry: -entry[1][1]):
            several = f"  ({count} folder{'s' if count > 1 else ''})" if kind in ("run", "derived") else ""
            print(f"  {size:6.1f} GB  {row.replace(home, '~', 1)}{several}")
    if planned.held:
        print("\nKept for you to look at:")
        for line in planned.held:
            print("  " + line.replace(home, "~"))

    if not planned.items:
        print("\nNothing to delete.")
        return 0
    if not arguments.apply:
        print(f"\n{total:.1f} GB could be freed. Nothing was deleted; run 'make prune APPLY=1' to delete the above.")
        return 0
    failures = apply(planned, repo)
    print(f"\nDeleted {len(planned.items) - len(failures)} of {len(planned.items)}, about {total:.1f} GB.")
    for line in failures:
        print("  failed: " + line, file=sys.stderr)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
