# SPDX-License-Identifier: GPL-3.0-or-later
"""Small synthetic GRP and script records, independent of the local PC discs."""
import base64
from pathlib import Path
import struct
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import pcanim


class NativeAnimationTests(unittest.TestCase):
    def test_both_directories(self):
        for pos in (0, 8):
            code = bytearray(48)
            if pos:
                struct.pack_into("<H", code, 0, pos)
            struct.pack_into("<4H", code, pos, 45, 16, 65535, 0)
            struct.pack_into("<4sB3xHH", code, 16, b"SCPE", 1, 28, 36)
            self.assertEqual(pcanim.headers(code)[45], (28, 36))
            code[20] = 33
            with self.assertRaises(ValueError):
                pcanim.headers(code)

    def test_wait_loop_and_offsets(self):
        # Intro pose followed by a two-pose loop with signed offsets.
        data = bytes([0, 0, 0, 0, 5, 3, 4, 254, 3, 0, 17, 0, 5, 2, 0, 34, 0, 6, 3, 7, 7, 6, 0])
        t = pcanim.track(data, 1, 0, "move")
        self.assertEqual(t["keys"], [[3, 0, 0, 0, 0], [5, 17, -2, 3, 0], [10, 34, -2, 3, 0]])
        self.assertEqual(t["loop"], 3)

    def test_walking_distance_is_timed_and_bounded_by_the_animation(self):
        data = bytes([0, 41, 0, 5, 2, 41, 5, 5, 1, 5, 3, 41, 2, 5, 1, 7, 5, 0])
        walk = pcanim.track(data, 1, 0, "move")
        self.assertEqual(walk["stride"], [0, 5, 5, 2])
        self.assertEqual([key[0] for key in walk["keys"]], [2, 3, 6, 7])
        self.assertEqual(walk["loop"], 2)
        self.assertNotIn("stride", pcanim.track(data, 1, 0, "attack"))
        self.assertNotIn("stride", pcanim.track(bytes([0, 5, 1, 22]), 1, 0, "move"))

    def test_directory_calls_and_long_tail(self):
        # A sound list is skipped, the subroutine changes frame and returns.
        data = bytes([0, 25, 2, 4, 0, 7, 0, 53, 15, 0, 5, 2, 5, 125, 22, 0, 51, 0, 54])
        self.assertEqual(pcanim.track(data, 1, 0, "attack")["keys"], [[2, 51, 0, 0, 0]])
        data = bytes([0, 9, 5, 0, 254, 3, 52, 0, 0, 7, 0, 5, 2, 22])
        t = pcanim.track(data, 1, 0, "death")
        self.assertEqual(t["layers"], [[0, 5, -2, 3, 1]])
        self.assertEqual(t["keys"], [[2, 7, 0, 0, 1]])

    def test_tileset_variant_and_engine_frames(self):
        data = bytes([0, 1, 0, 0, 5, 2, 43, 17, 5, 1, 22])
        self.assertEqual(pcanim.track(data, 1, 6, "idle")["keys"][0][1], 6)
        self.assertEqual(pcanim.track(data, 1, 6, "idle", count=4)["keys"][0][1], 0)
        self.assertEqual(pcanim.track(data, 1, 6, "idle")["keys"][1][1], 17)

    def test_firing_and_damage_are_distinct_events(self):
        data = bytes([0, 5, 3, 24, 69, 0, 38, 5, 2, 27, 22])
        clip = pcanim.track(data, 1, 0, "attack")
        self.assertEqual(clip["fire"], [[3, -1]])
        self.assertEqual(clip["sounds"], [[3, [69]]])
        self.assertEqual(clip["damage"], [5])
        data = bytes([0, 5, 1, 49, 24, 5, 1, 49, 52, 5, 1, 49, 80, 22])
        self.assertEqual(pcanim.track(data, 1, 0, "repeat")["fire"], [[1, 24], [2, 52], [3, 80]])
        self.assertNotIn("fire", pcanim.track(data, 1, 0, "move"))
        data = bytes([0, 28, 2, 60, 0, 61, 0, 5, 2, 28, 0, 22])
        clip = pcanim.track(data, 1, 0, "attack")
        self.assertEqual(clip["fire"], [[0, -1], [2, -1]])
        self.assertEqual(clip["sounds"], [[0, [60, 61]]])

    def test_malformed_and_non_yielding_scripts(self):
        with self.assertRaises(ValueError):
            pcanim.track(bytes([0, 0, 77]), 1, 0, "idle")
        with self.assertRaises(ValueError):
            pcanim.track(bytes([0, 248]), 1, 0, "idle")
        self.assertEqual(len(pcanim.track(bytes([0, 7, 1, 0]), 1, 0, "idle")["keys"]), 1)

    def test_shared_pixels_preserve_distinct_pivots(self):
        block = struct.pack("<3H", 2, 10, 12)
        for x in (2, 5):
            block += struct.pack("<4BI", x, 3, 2, 1, 22)
        block += bytes([2, 0, 2, 4, 7])
        s = pcanim.sheet(block, bytes(768))
        rects = list(struct.iter_unpack("<4H2h", base64.b64decode(s["rects"])))
        self.assertEqual(rects, [(0, 0, 2, 1, -3, -3), (0, 0, 2, 1, 0, -3)])
        with self.assertRaises(ValueError):
            pcanim.sheet(block[:14] + bytes([9]) + block[15:], bytes(768))
