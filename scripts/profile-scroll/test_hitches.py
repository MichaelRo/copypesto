# SPDX-License-Identifier: MIT
import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
HITCHES = os.path.join(HERE, "hitches.py")


class HitchesScriptTests(unittest.TestCase):
    def run_hitches(self, hitches_xml, lifetimes_xml):
        tmpdir = tempfile.TemporaryDirectory()
        self.addCleanup(tmpdir.cleanup)
        base = os.path.join(tmpdir.name, "sample")
        with open(f"{base}-hitches.xml", "w") as handle:
            handle.write(hitches_xml)
        with open(f"{base}-hitches-frame-lifetimes.xml", "w") as handle:
            handle.write(lifetimes_xml)
        proc = subprocess.run([sys.executable, HITCHES, base], capture_output=True, text=True, check=True)
        return proc.stdout

    def test_whenFrameLifetimesCarryProcessColumn_thenPestoScopeIsReported(self):
        hitches_xml = """<trace-query-result><row>
            <start-time>1000</start-time><duration>25000000</duration><process fmt="Pesto (123)">123</process>
        </row></trace-query-result>"""
        rows = "".join(
            f'<row><start-time>{i * 16_000_000}</start-time><duration>{(16 + (i % 3)) * 1_000_000}</duration>'
            f'<process fmt="Pesto (123)">123</process></row>'
            for i in range(20)
        )
        out = self.run_hitches(hitches_xml, f"<trace-query-result>{rows}</trace-query-result>")
        self.assertIn("pesto hitches: 1 total ms 25 worst 25 ms", out)
        self.assertIn("frame lifetime ms (Pesto, n=20):", out)
        self.assertIn("frame lifetime quartiles (Pesto, time-ordered):", out)

    def test_whenFrameLifetimesOmitProcessColumnOnMacOS27_thenDisplayScopeIsReported(self):
        hitches_xml = """<trace-query-result><row>
            <start-time>1000</start-time><duration>42000000</duration><process fmt="Pesto (123)">123</process>
        </row></trace-query-result>"""
        rows = "".join(
            f'<row><start-time>{i * 16_000_000}</start-time><duration>{(16 + (i % 4) * 5) * 1_000_000}</duration>'
            f'<display-name fmt="Built-in Retina Display">1</display-name></row>'
            for i in range(20)
        )
        out = self.run_hitches(hitches_xml, f"<trace-query-result>{rows}</trace-query-result>")
        self.assertIn("pesto hitches: 1 total ms 42 worst 42 ms", out)
        self.assertIn("frame lifetime ms (display, n=20):", out)
        self.assertIn("frame lifetime quartiles (display, time-ordered):", out)

    def test_whenProcessColumnExistsButPestoHasZeroFrames_thenFailsClosedWithoutDisplayFallback(self):
        hitches_xml = "<trace-query-result></trace-query-result>"
        rows = "".join(
            f'<row><start-time>{i * 16_000_000}</start-time><duration>16000000</duration>'
            f'<process fmt="WindowServer (88)">88</process></row>'
            for i in range(20)
        )
        out = self.run_hitches(hitches_xml, f"<trace-query-result>{rows}</trace-query-result>")
        self.assertNotIn("frame lifetime ms (Pesto", out)
        self.assertNotIn("frame lifetime ms (display", out)

    def test_whenHitchesSpanTimeAndCellsAreUnsortedOrMalformed_thenQuartilesSortByTimeSafely(self):
        hitches_xml = """<trace-query-result>
            <row><start-time>1000</start-time><duration>20000000</duration><process fmt="Pesto (1)">1</process></row>
            <row><start-time>2000</start-time><duration>30000000</duration><process fmt="Pesto (1)">1</process></row>
            <row><start-time>3000</start-time><duration>40000000</duration><process fmt="Pesto (1)">1</process></row>
            <row><start-time>4000</start-time><duration>50000000</duration><process fmt="Pesto (1)">1</process></row>
            <row><start-time>5000</start-time><duration>sentinel</duration><process fmt="Pesto (1)">1</process></row>
        </trace-query-result>"""
        # Reverse time order to ensure sorting places slow late frames in Q4 rather than Q1.
        rows = "".join(
            f'<row><start-time>{(19 - i) * 16_000_000}</start-time>'
            f'<duration>{(40 if (19 - i) >= 15 else 16) * 1_000_000}</duration>'
            f'<display-name fmt="Built-in Retina Display">1</display-name></row>'
            for i in range(20)
        )
        out = self.run_hitches(hitches_xml, f"<trace-query-result>{rows}</trace-query-result>")
        self.assertIn("pesto hitch quartiles (time-ordered): Q1(1/20ms) | Q2(1/30ms) | Q3(1/40ms) | Q4(1/50ms)", out)
        self.assertIn("Q1(p50=16.0 p95=16.0 max=16.0)", out)
        self.assertIn("Q4(p50=40.0 p95=40.0 max=40.0)", out)


if __name__ == "__main__":
    unittest.main()
