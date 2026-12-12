# SPDX-License-Identifier: MIT
import unittest

from preview_edit import has_motion_samples, timing


class PreviewEditTests(unittest.TestCase):
    def test_when_a_source_is_only_30_fps_then_refuse_to_double_its_frames(self):
        self.assertFalse(has_motion_samples([frame / 30 for frame in range(60)]))
        self.assertTrue(has_motion_samples([0] + [4 + frame / 60 for frame in range(30)]))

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
