# SPDX-License-Identifier: MIT
import unittest
from keyboard_edit import tap_moment, tap_target, pulse


class KeyboardEditTests(unittest.TestCase):
    def test_uses_the_first_sustained_keyboard_transition(self):
        values = [0.0] * 300
        values[140] = 1.0
        values[182:] = [12.0] * 118
        self.assertEqual(tap_moment(values), 182)

    def test_refuses_a_capture_missing_insertion(self):
        with self.assertRaises(ValueError):
            tap_moment([0.0] * 300)

    def test_uses_the_recorded_button_center(self):
        self.assertEqual(tap_target("Keyboard movie ready 125 815", 880, 2000), (110, 1630))

    def test_rejects_missing_and_offscreen_positions(self):
        for log in ("Keyboard movie ready", "Keyboard movie ready 150 9999", "Keyboard movie ready 0 865"):
            with self.assertRaises(ValueError):
                tap_target(log, 1080, 1440)

    def test_does_not_mistake_a_one_frame_flash_for_insertion(self):
        values = [0.0] * 300
        values[125] = 20.0
        with self.assertRaises(ValueError):
            tap_moment(values)

    def test_cue_only_shows_around_insertion(self):
        self.assertEqual(pulse(-1), 0.0)
        self.assertEqual(pulse(1), 0.0)
        self.assertEqual(pulse(-0.1), 1.0)
        self.assertEqual(pulse(0), 0.0)


if __name__ == "__main__":
    unittest.main()
