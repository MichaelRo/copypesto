# SPDX-License-Identifier: MIT
import importlib.util
import os
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("check_budget", os.path.join(HERE, "check-budget.py"))
budget = importlib.util.module_from_spec(spec)
spec.loader.exec_module(budget)


class CheckBudgetTests(unittest.TestCase):
    def test_whenAllMetricsWithinBudget_thenPasses(self):
        output = (
            "pesto hitches: 12 total ms 210 worst 45 ms\n"
            "frame lifetime ms (Pesto, n=420): median 8.3 p95 16.7 max 45.0\n"
        )
        summary, failures = budget.evaluate("mixed", output)
        self.assertEqual(failures, [])
        self.assertIn("worst 45 ms", summary)
        self.assertIn("Pesto p95 16.7 ms", summary)

    def test_whenWorstSingleHitchExceeds100ms_thenFails(self):
        output = (
            "pesto hitches: 3 total ms 180 worst 142 ms\n"
            "frame lifetime ms (Pesto, n=420): median 8.3 p95 16.7 max 142.0\n"
        )
        _, failures = budget.evaluate("mixed", output)
        self.assertTrue(any("worst single hitch" in f for f in failures))

    def test_whenPestoP95Exceeds33ms_thenFails(self):
        output = (
            "pesto hitches: 10 total ms 250 worst 40 ms\n"
            "frame lifetime ms (Pesto, n=420): median 16.7 p95 41.2 max 60.0\n"
        )
        _, failures = budget.evaluate("large", output)
        self.assertTrue(any("Pesto frame lifetime p95" in f for f in failures))

    def test_whenUnknownSeedHasBadWorstHitch_thenStillFailsOnUniversalCeiling(self):
        output = (
            "pesto hitches: 2 total ms 220 worst 160 ms\n"
            "frame lifetime ms (Pesto, n=200): median 8.3 p95 16.7 max 160.0\n"
        )
        _, failures = budget.evaluate("realistic", output)
        self.assertTrue(any("worst single hitch" in f for f in failures))

    def test_whenPestoFrameLifetimeSummaryMissing_thenFailsClosed(self):
        output = "pesto hitches: 0 total ms 0 worst 0 ms\n"
        _, failures = budget.evaluate("realistic", output)
        self.assertTrue(any("frame lifetime ms (Pesto" in f for f in failures))

    def test_whenDisplayFrameLifetimeSummaryUsedOnMacOS27_thenPassesWithinBudget(self):
        output = (
            "pesto hitches: 12 total ms 210 worst 45 ms\n"
            "frame lifetime ms (display, n=1373): median 16.1 p95 33.3 max 45.0\n"
        )
        summary, failures = budget.evaluate("mixed", output)
        self.assertEqual(failures, [])
        self.assertIn("display p95 33.3 ms", summary)

    def test_whenDisplayFrameLifetimeP95Exceeds33ms_thenFails(self):
        output = (
            "pesto hitches: 12 total ms 210 worst 45 ms\n"
            "frame lifetime ms (display, n=1373): median 16.1 p95 38.9 max 45.0\n"
        )
        _, failures = budget.evaluate("realistic", output)
        self.assertTrue(any("display frame lifetime p95" in f for f in failures))

    def test_whenWorstHitchSummaryMissing_thenFailsClosed(self):
        output = (
            "pesto hitches: 0 total ms 0\n"
            "frame lifetime ms (Pesto, n=200): median 8.3 p95 16.7 max 20.0\n"
        )
        _, failures = budget.evaluate("mixed", output)
        self.assertTrue(any("worst ... ms" in f for f in failures))


if __name__ == "__main__":
    unittest.main()
