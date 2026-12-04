# SPDX-License-Identifier: MIT
import importlib.util
import json
import os
import shutil
import subprocess
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SPEC = importlib.util.spec_from_file_location("park_locales", os.path.join(HERE, "park-locales.py"))
PARK = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(PARK)


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


def catalog(strings):
    return {"sourceLanguage": "en", "strings": strings, "version": "1.0"}


SAMPLE = catalog({
    "Hello": {"localizations": {"en": unit("Hello"), "he": unit("שלום"), "de": unit("Hallo")}},
    "Odd order": {"extractionState": "manual", "localizations": {"de": unit("Ordnung"), "en": unit("Order")}},
    "English only": {"localizations": {"en": unit("Only")}},
    "No locs": {"extractionState": "manual"},
})


class ParkLocalesTests(unittest.TestCase):
    def test_whenParked_thenLiveCatalogHoldsOnlyEnglish(self):
        kept, _ = PARK.park(SAMPLE)
        for entry in kept["strings"].values():
            self.assertLessEqual(set(entry.get("localizations", {})), {"en"})
        self.assertEqual(kept["strings"]["Hello"]["localizations"]["en"], unit("Hello"))
        self.assertEqual(kept["sourceLanguage"], "en")

    def test_whenParked_thenEveryTranslationIsKeptAndEnglishOnlyKeysAreSkipped(self):
        _, parked = PARK.park(SAMPLE)
        self.assertEqual(set(parked["strings"]), {"Hello", "Odd order"})
        self.assertEqual(parked["strings"]["Hello"]["localizations"]["he"], unit("שלום"))

    def test_whenParkedThenRestored_thenCatalogIsIdentical(self):
        kept, parked = PARK.park(SAMPLE)
        restored, stale = PARK.restore(kept, parked)
        self.assertEqual(restored, SAMPLE)
        self.assertEqual(list(restored["strings"]["Odd order"]["localizations"]), ["de", "en"])
        self.assertEqual(stale, [])

    def test_whenLiveKeyWasRemoved_thenRestoreReportsItStale(self):
        kept, parked = PARK.park(SAMPLE)
        del kept["strings"]["Hello"]
        restored, stale = PARK.restore(kept, parked)
        self.assertEqual(stale, ["Hello"])
        self.assertNotIn("Hello", restored["strings"])

    def test_whenParkedTwice_thenSecondRunChangesNothing(self):
        kept, parked = PARK.park(SAMPLE)
        kept_again, parked_again = PARK.park(kept, parked)
        self.assertEqual(kept_again, kept)
        self.assertEqual(parked_again, parked)

    def test_whenCommandRunsOnFiles_thenRestoreIsByteForByte(self):
        with tempfile.TemporaryDirectory() as folder:
            resources, parked = os.path.join(folder, "r"), os.path.join(folder, "p")
            os.makedirs(resources)
            originals = {}
            for name in PARK.CATALOGS:
                PARK.dump(SAMPLE, os.path.join(resources, name))
                with open(os.path.join(resources, name), "rb") as handle:
                    originals[name] = handle.read()
            PARK.run(resources, parked, restoring=False)
            for name in PARK.CATALOGS:
                with open(os.path.join(resources, name), encoding="utf-8") as handle:
                    self.assertNotIn("Hallo", handle.read())
            PARK.run(resources, parked, restoring=True)
            for name in PARK.CATALOGS:
                with open(os.path.join(resources, name), "rb") as handle:
                    self.assertEqual(handle.read(), originals[name])

    def test_whenRealCatalogsFromGitAreParkedAndRestored_thenByteForByte(self):
        with tempfile.TemporaryDirectory() as folder:
            resources, parked = os.path.join(folder, "r"), os.path.join(folder, "p")
            os.makedirs(resources)
            originals = {}
            for name in PARK.CATALOGS:
                blob = subprocess.run(
                    ["git", "show", f"origin/main:Sources/Resources/{name}"], cwd=ROOT, capture_output=True
                )
                if blob.returncode != 0:
                    self.skipTest("origin/main is not available")
                originals[name] = blob.stdout
                with open(os.path.join(resources, name), "wb") as handle:
                    handle.write(blob.stdout)
            if any(json.loads(data)["strings"] and not any(
                    len(e.get("localizations", {})) > 1 for e in json.loads(data)["strings"].values()
            ) for data in originals.values()):
                self.skipTest("origin/main catalogs are already English only")
            PARK.run(resources, parked, restoring=False)
            PARK.run(resources, parked, restoring=True)
            for name in PARK.CATALOGS:
                with open(os.path.join(resources, name), "rb") as handle:
                    self.assertEqual(handle.read(), originals[name])


if __name__ == "__main__":
    unittest.main()
