# SPDX-License-Identifier: MIT
import unittest

from preview_edit import timing


class PreviewEditTests(unittest.TestCase):
    def test_when_phone_stops_updating_then_hold_last_frame(self):
        self.assertEqual(timing([4, 9, 15.25]), (2, 16.25))

    def test_when_pad_has_a_long_tail_then_leave_three_seconds(self):
        self.assertEqual(timing([4, 7, 12, 18.5]), (2, 19.5))

    def test_when_capture_is_blank_or_stalled_then_reject(self):
        for transitions in ([], [1], [1, 2, 3], [4, 14, 35]):
            with self.assertRaises(ValueError):
                timing(transitions)


if __name__ == "__main__":
    unittest.main()
