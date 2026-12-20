#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Judges the test output of a verify run: counts, floors and skips.

  verify_judge.py core  CORE_LOG
  verify_judge.py hosted TESTS_JSON [--no-ui] [--snapshots]   (TESTS_JSON: `xcresulttool get test-results tests --compact`)
  verify_judge.py mobile IPHONE_JSON IPAD_JSON [--no-ui] [--phone-only] [--pad-ui-only]
                                                               (the PestoMobile scheme on each simulator;
                                                               CI runs the iPhone's unit tests only)

Prints a one-line summary, then one line per problem. Exits 1 when a floor is missed or a test was skipped that
scripts/verify-allowed-skips.txt does not name, so a green summary cannot hide tests that did not run.
"""
import json
import os
import pathlib
import re
import sys

CORE_SWIFT_TESTING_FLOOR = 3920
REGRESSION_SWIFT_TESTING_FLOOR = 345
CORE_XCTEST_FLOOR = 48
HOSTED_FLOOR = 610
UI_FLOOR = 355
SNAPSHOT_FLOOR = 160
MOBILE_UNIT_FLOOR = 980
MOBILE_UI_FLOOR = 105

ALLOWED_SKIPS_FILE = pathlib.Path(__file__).with_name("verify-allowed-skips.txt")


def allowed_skips(path=ALLOWED_SKIPS_FILE):
    lines = path.read_text().splitlines() if path.exists() else []
    return [line.strip() for line in lines if line.strip() and not line.startswith("#")]


def is_allowed(name, allowed):
    return any(pattern in name for pattern in allowed)


MENU_BAR_SKIPS = (
    "ClearHistoryTests", "QuitBehaviourTests", "UpdateFlowTests/test_checkForUpdatesInTheMenu",
    "UpdateFlowTests/test_developmentBuild", "PasteboardAccessUITests", "PanelsAndMenuTests/test_statusMenu",
    "PanelsAndMenuTests/test_statusItem", "SettingsFlowTests/test_menuBarIcon_canBeHidden_andComesBack",
)

MAX_RETRIED_TESTS = int(os.environ.get("PESTO_VERIFY_MAX_RETRIES", "3"))


def is_menu_bar_skip(name):
    return any(pattern in name for pattern in MENU_BAR_SKIPS)


def judge_core(log, allowed=None):
    allowed = allowed_skips() if allowed is None else allowed
    text = re.sub(r"\x1b\[[0-9;]*m", "", log)
    runs = [int(n) for n in re.findall(r"Test run with (\d+) tests?", text)]
    executed = [int(n) for n in re.findall(r"Executed (\d+) tests?", text)]
    swift_testing = max(runs, default=0)
    regression = min(runs) if len(runs) >= 2 else 0
    xctest = executed[-1] if executed else 0
    skipped = re.findall(r'Test "(.*?)" skipped', text)
    skipped += re.findall(r"Test Case '-\[(.*?)\]' skipped", text)
    problems = []
    if len(runs) < 2:
        problems.append(f"expected 2 Swift Testing runs (Core and Regression), saw {len(runs)}")
    if swift_testing < CORE_SWIFT_TESTING_FLOOR:
        problems.append(f"only {swift_testing} Swift Testing tests ran, expected at least {CORE_SWIFT_TESTING_FLOOR}")
    if len(runs) >= 2 and regression < REGRESSION_SWIFT_TESTING_FLOOR:
        problems.append(
            f"only {regression} Regression Swift Testing tests ran, expected at least {REGRESSION_SWIFT_TESTING_FLOOR}"
        )
    if xctest < CORE_XCTEST_FLOOR:
        problems.append(f"only {xctest} XCTest tests ran, expected at least {CORE_XCTEST_FLOOR}")
    problems += [f"unexpected skip: {name}" for name in skipped if not is_allowed(name, allowed)]
    summary = f"{swift_testing} Swift Testing + {xctest} XCTest, {len(skipped)} skipped"
    if len(runs) > 1:
        summary += f" (runs: {'+'.join(map(str, runs))})"
    return summary, problems


def collect_cases(tree):
    cases = []

    def walk(node, bundle):
        if node.get("nodeType") in ("Unit test bundle", "UI test bundle"):
            bundle = node.get("name")
        if node.get("nodeType") == "Test Case":
            reps = [c.get("result") for c in node.get("children", []) if c.get("nodeType") == "Repetition"]
            retried = node.get("result") == "Passed" and "Failed" in reps
            cases.append((bundle, node.get("nodeIdentifier", node.get("name", "?")), node.get("result"), retried))
        for child in node.get("children", []):
            walk(child, bundle)

    for node in tree.get("testNodes", []):
        walk(node, None)
    return cases


def judge_hosted(tree, includes_ui=True, includes_snapshots=False, allowed=None):
    allowed = allowed_skips() if allowed is None else allowed
    cases = collect_cases(tree)
    passed = {"PestoTests": 0, "PestoUITests": 0, "PestoSnapshotTests": 0}
    skipped = []
    retried = []
    for bundle, identifier, result, was_retried in cases:
        if result == "Passed" and bundle in passed:
            passed[bundle] += 1
            if was_retried:
                retried.append(identifier)
        elif result == "Skipped":
            skipped.append(identifier)
    problems = []
    if passed["PestoTests"] < HOSTED_FLOOR:
        problems.append(f"only {passed['PestoTests']} hosted tests passed, expected at least {HOSTED_FLOOR}")
    if includes_ui and passed["PestoUITests"] < UI_FLOOR:
        problems.append(f"only {passed['PestoUITests']} UI tests passed, expected at least {UI_FLOOR}")
    if includes_snapshots and passed["PestoSnapshotTests"] < SNAPSHOT_FLOOR:
        problems.append(
            f"only {passed['PestoSnapshotTests']} snapshot tests passed, expected at least {SNAPSHOT_FLOOR}"
        )
    if len(retried) > MAX_RETRIED_TESTS:
        problems.append(
            f"{len(retried)} tests needed retry ({', '.join(retried[:5])}); limit is {MAX_RETRIED_TESTS}"
        )
    problems += [f"unexpected skip: {name}" for name in skipped if not is_allowed(name, allowed)]
    summary = f"hosted={passed['PestoTests']} ui={passed['PestoUITests']} skipped={len(skipped)}"
    if retried:
        summary += f" retried={len(retried)}"
    crowded = [name for name in skipped if is_menu_bar_skip(name)]
    if crowded:
        summary += f" (menu bar too full for Pesto's icon: {len(crowded)} status-menu tests skipped; close a menu-bar app and re-run)"
    if includes_snapshots:
        summary += f" snapshots={passed['PestoSnapshotTests']}"
    return summary, problems


def judge_mobile(phone_tree, pad_tree, includes_ui=True, allowed=None, phone_only=False, pad_ui_only=False):
    """An iOS UI test that belongs to one device skips on the other (`XCTSkipUnless`), so a skip counts only when the
    same test passed on neither device. With `--pad-ui-only`, the unit suite runs only on iPhone."""
    allowed = allowed_skips() if allowed is None else allowed
    unit = {}
    ui_passed = set()
    ui_skipped = set()
    retried = []
    problems = []
    devices = (("iPhone", phone_tree),) if phone_only else (("iPhone", phone_tree), ("iPad", pad_tree))
    for device, tree in devices:
        unit[device] = 0
        for bundle, identifier, result, was_retried in collect_cases(tree):
            if bundle == "PestoMobileTests":
                if result == "Passed":
                    unit[device] += 1
                    if was_retried:
                        retried.append(f"{device}:{identifier}")
                elif result == "Skipped" and not is_allowed(identifier, allowed):
                    problems.append(f"unexpected skip on {device}: {identifier}")
            elif bundle == "PestoMobileUITests":
                if result == "Passed":
                    ui_passed.add(identifier)
                    if was_retried:
                        retried.append(f"{device}:{identifier}")
                elif result == "Skipped":
                    ui_skipped.add(identifier)
        if (device == "iPhone" or not pad_ui_only) and unit[device] < MOBILE_UNIT_FLOOR:
            problems.append(f"only {unit[device]} {device} unit tests passed, expected at least {MOBILE_UNIT_FLOOR}")
    if includes_ui:
        if len(ui_passed) < MOBILE_UI_FLOOR:
            problems.append(f"only {len(ui_passed)} iOS UI tests passed, expected at least {MOBILE_UI_FLOOR}")
        problems += [
            f"unexpected skip: {name}"
            for name in sorted(ui_skipped - ui_passed)
            if not is_allowed(name, allowed)
        ]
    if len(retried) > MAX_RETRIED_TESTS:
        problems.append(
            f"{len(retried)} mobile tests needed retry ({', '.join(retried[:5])}); limit is {MAX_RETRIED_TESTS}"
        )
    pad = "iPad not run" if phone_only else ("iPad ui-only" if pad_ui_only else f"iPad unit={unit['iPad']}")
    summary = f"iPhone unit={unit['iPhone']} {pad} ui={len(ui_passed)}"
    if retried:
        summary += f" retried={len(retried)}"
    return summary, problems


def main(argv):
    if len(argv) < 3 or argv[1] not in ("core", "hosted", "mobile"):
        print(__doc__)
        return 2
    if argv[1] == "mobile":
        if len(argv) < 4:
            print(__doc__)
            return 2
        phone, pad = (json.loads(pathlib.Path(p).read_text()) for p in argv[2:4])
        summary, problems = judge_mobile(
            phone, pad, includes_ui="--no-ui" not in argv, phone_only="--phone-only" in argv,
            pad_ui_only="--pad-ui-only" in argv
        )
    elif argv[1] == "core":
        summary, problems = judge_core(pathlib.Path(argv[2]).read_text(errors="replace"))
    else:
        tree = json.loads(pathlib.Path(argv[2]).read_text())
        summary, problems = judge_hosted(
            tree, includes_ui="--no-ui" not in argv, includes_snapshots="--snapshots" in argv
        )
    print(summary)
    for problem in problems:
        print(f"PROBLEM: {problem}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
