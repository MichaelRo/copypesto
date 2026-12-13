#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""One line per failing test from an xcresult summary, or the arguments that re-run just those tests.

    verify_failures.py <tests-summary.json>                 one line per failure: target/Suite/test: message
    verify_failures.py <tests-summary.json> --only-testing  -only-testing:... arguments for xcodebuild

A failure with no test of its own (the UI-test runner timing out before any test started) re-runs its whole target.
"""
import json
import sys

MESSAGE_LIMIT = 240


def identifier(failure):
    """target/Suite/test for a failure that names a test, else None."""
    name = failure.get("testIdentifierString", "")
    if "/" not in name:
        return None
    return "%s/%s" % (failure.get("targetName", "?"), name.removesuffix("()"))


def one_line(text):
    text = " ".join((text or "").split("\n")[0].split())
    return text if len(text) <= MESSAGE_LIMIT else text[:MESSAGE_LIMIT] + "…"


def mobile_tree(path):
    tree = json.load(open(path))
    passed = failed = skipped = 0
    failures = []

    def first_failure_msg(node):
        for child in node.get("children") or []:
            if child.get("nodeType") == "Failure Message":
                return one_line(child.get("name", ""))
            nested = first_failure_msg(child)
            if nested:
                return nested
        return ""

    def walk(node, bundle):
        nonlocal passed, failed, skipped
        if node.get("nodeType") in ("Unit test bundle", "UI test bundle"):
            bundle = node.get("name") or bundle
        if node.get("nodeType") == "Test Case":
            result = node.get("result")
            if result == "Passed":
                passed += 1
            elif result == "Failed":
                failed += 1
                ident = (node.get("nodeIdentifier") or node.get("name") or "?").removesuffix("()")
                msg = first_failure_msg(node)
                label = f"{bundle}/{ident}" if bundle else ident
                failures.append(f"FAILED: {label}: {msg}" if msg else f"FAILED: {label}")
            elif result == "Skipped":
                skipped += 1
        for child in node.get("children") or []:
            walk(child, bundle)

    for node in tree.get("testNodes") or []:
        walk(node, None)
    print(f"passed={passed} failed={failed} skipped={skipped}")
    for line in failures:
        print(line)


def main():
    if len(sys.argv) >= 3 and sys.argv[1] == "--mobile-tree":
        mobile_tree(sys.argv[2])
        return
    summary = json.load(open(sys.argv[1]))
    failures = summary.get("testFailures") or []
    if "--only-testing" in sys.argv[2:]:
        whole_targets = {f.get("targetName", "?") for f in failures if identifier(f) is None}
        tests = {identifier(f) for f in failures if identifier(f) and f.get("targetName", "?") not in whole_targets}
        for argument in sorted(whole_targets) + sorted(tests):
            print("-only-testing:%s" % argument)
        return
    for failure in failures:
        label = identifier(failure) or "%s: %s" % (failure.get("targetName", "?"), failure.get("testIdentifierString", "?"))
        print("%s: %s" % (label, one_line(failure.get("failureText"))))


if __name__ == "__main__":
    main()
