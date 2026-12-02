#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Parks every non-English translation out of the String Catalogs, or restores them.

Pesto ships in English only (ADR 0096). The translations are kept, not deleted: `park` moves each non-English
localization from Sources/Resources/<Catalog>.xcstrings into localization/parked/<Catalog>.xcstrings (same JSON format,
outside every target), and `--restore` merges them back. Park then restore reproduces the original catalog byte for byte.

    python3 scripts/park-locales.py              # park
    python3 scripts/park-locales.py --restore    # un-park (have a native speaker review each language first)
"""
import argparse
import json
import os
import sys

CATALOGS = ["Localizable.xcstrings", "InfoPlist.xcstrings", "AppShortcuts.xcstrings"]
SOURCE_LANGUAGE = "en"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def load(path):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


def dump(document, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(json.dumps(document, ensure_ascii=False, indent=2, separators=(",", ": ")) + "\n")


def park(live, parked=None):
    """The English-only catalog and the parked translations (merged into `parked` when it is given)."""
    parked = parked or {"sourceLanguage": live["sourceLanguage"], "strings": {}, "version": live["version"]}
    kept = dict(live, strings={})
    for key, entry in live["strings"].items():
        localizations = entry.get("localizations", {})
        others = {code: value for code, value in localizations.items() if code != SOURCE_LANGUAGE}
        if others:
            record = parked["strings"].setdefault(key, {"localizations": {}})
            record["localizations"].update(others)
            if SOURCE_LANGUAGE in localizations:
                position = list(localizations).index(SOURCE_LANGUAGE)
                if position:
                    record["sourceIndex"] = position
        kept_entry = dict(entry)
        if SOURCE_LANGUAGE in localizations:
            kept_entry["localizations"] = {SOURCE_LANGUAGE: localizations[SOURCE_LANGUAGE]}
        else:
            kept_entry.pop("localizations", None)
        kept["strings"][key] = kept_entry
    return kept, parked


def restore(live, parked):
    """The catalog with the parked translations merged back, and the parked keys the live catalog no longer has."""
    merged = dict(live, strings={})
    for key, entry in live["strings"].items():
        record = parked["strings"].get(key)
        merged_entry = dict(entry)
        if record:
            codes = [code for code in record["localizations"] if code != SOURCE_LANGUAGE]
            english = entry.get("localizations", {}).get(SOURCE_LANGUAGE)
            ordered = {code: record["localizations"][code] for code in codes}
            if english is not None:
                items = list(ordered.items())
                items.insert(record.get("sourceIndex", 0), (SOURCE_LANGUAGE, english))
                ordered = dict(items)
            merged_entry["localizations"] = ordered
        merged["strings"][key] = merged_entry
    stale = [key for key in parked["strings"] if key not in live["strings"]]
    return merged, stale


def run(resources, parked_dir, restoring):
    for name in CATALOGS:
        live_path, parked_path = os.path.join(resources, name), os.path.join(parked_dir, name)
        live = load(live_path)
        if restoring:
            if not os.path.exists(parked_path):
                print(f"{name}: nothing parked", file=sys.stderr)
                continue
            merged, stale = restore(live, load(parked_path))
            dump(merged, live_path)
            os.remove(parked_path)
            for key in stale:
                print(f"{name}: dropped stale parked key {key!r}", file=sys.stderr)
            print(f"{name}: restored")
        else:
            kept, parked = park(live, load(parked_path) if os.path.exists(parked_path) else None)
            dump(kept, live_path)
            dump(parked, parked_path)
            print(f"{name}: parked {len(parked['strings'])} keys")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--restore", action="store_true", help="merge the parked translations back")
    parser.add_argument("--resources", default=os.path.join(ROOT, "Sources", "Resources"))
    parser.add_argument("--parked", default=os.path.join(ROOT, "localization", "parked"))
    arguments = parser.parse_args(argv)
    run(arguments.resources, arguments.parked, arguments.restore)


if __name__ == "__main__":
    main()
