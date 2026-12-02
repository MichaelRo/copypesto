# SPDX-License-Identifier: MIT
import importlib.util
import os
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("scroll_cadence", os.path.join(HERE, "scroll_cadence.py"))
cadence = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cadence)


class CadenceTests(unittest.TestCase):
    def tsv(self, millis):
        handle = tempfile.NamedTemporaryFile("w", suffix=".tsv", delete=False)
        for ms in millis:
            handle.write(f"Shelf\tscrollFrame()\t{int(ms * 1e6)}\t{int(ms * 1e6)}\n")
        handle.close()
        self.addCleanup(os.unlink, handle.name)
        return handle.name

    def test_whenFramesComeEvenly_thenNoGapIsLate(self):
        values, frames = cadence.gaps(self.tsv([i * 8 for i in range(50)]))
        row = cadence.summarise(values, frames)
        self.assertEqual((row["frames"], row["over17"], row["over33"]), (50, 0.0, 0.0))

    def test_whenAFrameIsLate_thenItCountsOver33(self):
        values, frames = cadence.gaps(self.tsv([0, 8, 16, 24, 74, 82]))
        self.assertGreater(cadence.summarise(values, frames)["over33"], 0)

    def test_whenSweepsArePausedBetween_thenThePauseIsNotAGap(self):
        values, _ = cadence.gaps(self.tsv([0, 8, 16, 2_000, 2_008]))
        self.assertEqual(sorted(values), [8.0, 8.0, 8.0])

    def test_whenAFrameIsLateBy250ms_thenItIsAHitchNotASweepPause(self):
        values, _ = cadence.gaps(self.tsv([0, 8, 16, 266, 274]))
        self.assertIn(250.0, values)

    def test_whenTheHiddenShelfLaysOutBeforeTheBenchOpensIt_thenThoseFramesAreNotCounted(self):
        # ShelfPrewarm lays the hidden shelf out five seconds after launch; its first two frames are 130 ms apart and
        # nobody sees them. Only frames after the shelf the bench opened count.
        path = self.lines([
            (5_000, "scrollFrame(cards=0 bodyUs=0)"), (5_130, "scrollFrame(cards=2 bodyUs=63000)"),
            (140_000, "overlayShow"),
            (150_000, "scrollFrame(cards=9 bodyUs=9000)"), (150_016, "scrollFrame(cards=9 bodyUs=9000)"),
            (150_041, "scrollFrame(cards=12 bodyUs=11000)"),
        ])
        values, frames = cadence.gaps(path)
        self.assertEqual((frames, max(values)), (3, 25.0))
        self.assertEqual(cadence.where(path, top=1)[0]["gap"], 25.0)

    def lines(self, rows):
        handle = tempfile.NamedTemporaryFile("w", suffix=".tsv", delete=False)
        for ms, name in rows:
            handle.write(f"Shelf\t{name}\t{int(ms * 1e6)}\t{int(ms * 1e6)}\n")
        handle.close()
        self.addCleanup(os.unlink, handle.name)
        return handle.name

    def test_whenOneFrameIsLate_thenWhereNamesItsSweepFrameBodiesAndEvents(self):
        path = self.lines([
            (0, "overlayShow"),
            (1_000, "scrollFrame(cards=10 bodyUs=5000)"), (1_008, "scrollFrame(cards=10 bodyUs=5000)"),
            (2_000, "scrollFrame(cards=10 bodyUs=5000)"),
            (2_005, "scrollPhase(idle->interacting cards=10 bodyUs=5000)"),
            (2_120, "scrollFrame(cards=34 bodyUs=29000)"), (2_128, "scrollFrame(cards=35 bodyUs=30000)"),
        ])
        late = cadence.where(path, top=1)[0]
        self.assertEqual((late["gap"], late["at"], late["sweep"], late["frame"]), (120.0, 2000.0, 1, 1))
        self.assertEqual(late["built"], (24, 24.0))
        self.assertEqual(late["inside"], ["scrollPhase(idle->interacting cards=10 bodyUs=5000)"])

    def test_whenFramesCarryNoTotals_thenWhereStillPlacesTheGap(self):
        late = cadence.where(self.tsv([0, 8, 16, 90, 98]), top=1)[0]
        self.assertEqual((late["gap"], late["at"], late["built"]), (74.0, None, None))


if __name__ == "__main__":
    unittest.main()
