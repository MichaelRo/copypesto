# SPDX-License-Identifier: MIT
import unittest

from preview_edit import has_motion_samples, timing, trip_timing, web_dimensions, web_timing


class PreviewEditTests(unittest.TestCase):
    def test_when_small_selection_changes_fall_below_threshold_then_keep_them(self):
        self.assertEqual(trip_timing([4, 5, 10, 14]), (3, 15.25, []))

    def test_when_context_menu_waits_for_idle_then_only_shorten_the_gap(self):
        self.assertEqual(trip_timing([4, 5, 66, 67, 188, 189, 190, 192, 194, 196]), (3, 16, [(6, 65.5), (68, 187.5)]))

    def test_when_a_source_is_only_30_fps_then_refuse_to_double_its_frames(self):
        self.assertFalse(has_motion_samples([frame / 30 for frame in range(60)]))
        self.assertTrue(has_motion_samples([0] + [4 + frame / 60 for frame in range(30)]))

    def test_when_a_motion_burst_is_brief_then_check_the_decoded_changes_at_60_hz(self):
        self.assertTrue(has_motion_samples([frame / 60 for frame in range(10)], samples=10, span=0.17))
        self.assertFalse(has_motion_samples([frame / 30 for frame in range(30)], samples=10, span=0.17))

    def test_when_phone_stops_updating_then_hold_last_frame(self):
        self.assertEqual(timing([4, 9, 15.25]), (3, 15.25))

    def test_when_pad_has_a_long_tail_then_leave_two_seconds(self):
        self.assertEqual(timing([4, 7, 12, 18.5]), (3, 17.5))

    def test_when_capture_is_blank_or_stalled_then_reject(self):
        for transitions in ([], [1], [1, 2, 3], [4, 14, 35]):
            with self.assertRaises(ValueError):
                timing(transitions)

    def test_when_a_web_take_has_long_static_holds_then_keep_each_action_at_native_speed(self):
        segments, tail = web_timing([(3, 3.5), (6.5, 7), (7.3, 8.5), (11, 12)], 14, "ipad")
        self.assertEqual(segments, [(2, 4.25), (6, 9.25), (10.5, 12.75)])
        self.assertEqual(tail, 1.25)

    def test_when_a_phone_clip_is_saved_then_allow_time_to_read_it_before_search(self):
        segments, tail = web_timing([(4, 4.5), (8, 9), (9.5, 10)], 12, "iphone")
        self.assertEqual(segments, [(2.5, 5.75), (7.625, 10.375)])
        self.assertEqual(tail, 3)

    def test_when_a_web_take_has_a_native_screen_ratio_then_scale_without_cropping(self):
        self.assertEqual(web_dimensions(1320, 2868, "iphone"), (880, 1912))
        self.assertEqual(web_dimensions(2752, 2064, "ipad"), (1440, 1080))

    def test_when_pad_typing_adds_a_short_pause_then_only_trim_stationary_margins(self):
        actions = [(4.18, 4.22), (6, 6.53), (8.13, 8.16), (8.48, 8.5), (8.95, 9.13),
                   (10.92, 11.12), (11.67, 12.16), (12.87, 12.89)]
        segments, tail = web_timing(actions, 16, "ipad")
        for start, end in actions:
            self.assertTrue(any(a <= start and end <= b for a, b in segments))
        self.assertTrue(any(a <= 8.13 and b >= 9.13 for a, b in segments))
        self.assertGreaterEqual(tail, 0)
        self.assertAlmostEqual(sum(b - a for a, b in segments) + tail, 9)

    def test_when_a_web_take_cannot_fit_without_cutting_motion_then_reject(self):
        with self.assertRaises(ValueError):
            web_timing([(1, 2), (2.2, 6), (6.2, 11)], 12, "iphone")


if __name__ == "__main__":
    unittest.main()
