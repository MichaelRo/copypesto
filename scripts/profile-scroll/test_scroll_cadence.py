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

    def test_whenMidSweepHangExceeds350msWithInputPauses_thenHangIsReportedNotDropped(self):
        # Sweep 0 runs 0..1000 ms (450 ms hang at 100..550 ms, plus a 432 ms pre-pause hang 558..990 ms);
        # pause 0 runs 1000..1400 ms; sweep 1 has a normal 8 ms frame 1410..1418 and a 162 ms post-pause hitch 1418..1580.
        timeline = self.tsv([0, 8, 100, 550, 558, 990, 1410, 1418, 1580, 1588])
        inp = tempfile.NamedTemporaryFile("w", suffix=".input", delete=False)
        inp.write(f"sweep 0 {int(0 * 1e6)}\n")
        inp.write(f"pause 0 {int(1000 * 1e6)} {int(1400 * 1e6)}\n")
        inp.write(f"sweep 1 {int(1405 * 1e6)}\n")
        inp.close()
        self.addCleanup(os.unlink, inp.name)

        pauses = cadence.sweep_pauses(inp.name)
        values, _ = cadence.gaps(timeline, pauses=pauses)
        self.assertIn(450.0, values)
        self.assertIn(432.0, values)
        self.assertIn(162.0, values)
        self.assertEqual(values.count(8.0), 4)
        self.assertNotIn(420.0, values)
        top_three = cadence.where(timeline, top=3, inputs=cadence.sweep_starts(inp.name), pauses=pauses)
        self.assertEqual([item["gap"] for item in top_three], [450.0, 432.0, 162.0])
        # Pause increments sweep exactly once: sweep 0 holds 450 & 432 ms hangs, sweep 1 holds 162 ms hitch.
        self.assertEqual([item["sweep"] for item in top_three], [0, 0, 1])

    def test_whenDeepModeHasNoPauses_thenLongMidSweepHangIsStillReported(self):
        timeline = self.tsv([0, 8, 100, 550, 558])
        values, _ = cadence.gaps(timeline, pauses=[])
        self.assertIn(450.0, values)

    def test_whenPreSweepIdleSleepExists_thenMinStartExcludesIt(self):
        path = self.lines([
            (0, "overlayShow"),
            (100, "scrollFrame(cards=8 bodyUs=4000)"),
            (6_100, "scrollFrame(cards=8 bodyUs=4000)"),
            (6_116, "scrollFrame(cards=9 bodyUs=4500)"),
            (6_132, "scrollFrame(cards=10 bodyUs=5000)"),
        ])
        values, frames = cadence.gaps(path, pauses=[], min_start=6_000.0)
        self.assertEqual((frames, values), (3, [16.0, 16.0]))

    def test_whenGapsDegradeAcrossDistance_thenQuartilesExposeQ1ToQ4Degradation(self):
        values = [8.0] * 10 + [16.0] * 10 + [25.0] * 10 + [40.0] * 10
        qs = cadence.quartiles(values)
        self.assertEqual(len(qs), 4)
        self.assertEqual([q["p50"] for q in qs], [8.0, 16.0, 25.0, 40.0])
        self.assertEqual(qs[0]["over33"], 0.0)
        self.assertEqual(qs[3]["over33"], 100.0)

    def test_whenSustainedModeHasNoPauses_thenWhereAttributesSweepFromInputsAndSkipsBadTSVRows(self):
        handle = tempfile.NamedTemporaryFile("w", suffix=".tsv", delete=False)
        handle.write("category\tevent\tstart\tend\n")
        times = list(range(0, 2001, 50)) + [2120, 2128]
        for ms in times:
            handle.write(f"Shelf\tscrollFrame(cards=1 bodyUs=100)\t{int(ms * 1e6)}\t{int(ms * 1e6)}\n")
        handle.close()
        self.addCleanup(os.unlink, handle.name)
        late = cadence.where(handle.name, top=1, inputs=[0.0, 1000.0, 2000.0], pauses=[])[0]
        self.assertEqual(late["sweep"], 2)
        self.assertEqual(late["gap"], 120.0)


if __name__ == "__main__":
    unittest.main()
