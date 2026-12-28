# SPDX-License-Identifier: GPL-3.0-or-later
import struct
import sys
from pathlib import Path
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import rombuild
from test_rombuild import changes, scenario, section


def settings(size):
    return bytes([1])*228 + bytes(size-228)


def map_data(first=True):
    # All but the first name share an empty value. The last slot looks empty
    # but is referenced at an unaligned address in an opaque layer.
    names = struct.pack("<257H", 256, 515, *([514]*255)) + b"\0Existing\0"
    text = section(b"STR ", names)
    return ((text if first else b"") + section(b"UNIS", settings(4048)) + scenario() +
            section(b"UNIx", settings(4168)) + (b"" if first else text) + section(b"KEEP", b"X\0\1"))


def apply(data, rows, **extra):
    patch = dict(changes(data), version=5, retail=rows)
    return rombuild.apply(data, {**patch, **extra}, "008/008", 16)


class TestRetail(unittest.TestCase):
    unit = [20, 275, 0, 4, 390, 95, 25, "Vanguard"]

    def test_multiple_names_and_placements(self):
        other = [65, 125, 80, 2, 500, 105, 5, "Second"]
        for first in (True, False):
            data = map_data(first)
            new = apply(data, [other, self.unit], added=[[112, 48, 20, 1]])
            self.assertEqual(new, apply(data, [self.unit, other], added=[[112, 48, 20, 1]]))
            layers = {k: new[p:p+n] for k, (p, n) in rombuild.sections(new).items()}
            self.assertEqual(len(layers[b"UNIT"]), 72)
            self.assertEqual(struct.unpack_from("<3H", layers[b"UNIT"], 40), (112, 48, 20))
            table = layers[b"STR "]
            self.assertEqual(table[514:524], b"\0Existing\0")
            self.assertEqual(struct.unpack_from("<H", table, 512)[0], 514)
            self.assertTrue(new.endswith(section(b"KEEP", b"X\0\1")))
            for key in (b"UNIS", b"UNIx"):
                d = layers[key]
                self.assertEqual(d[0], 1)
                self.assertFalse(any(d[3648:]))
                for i, hp, shields, armor, time, cost, gas, label in (other, self.unit):
                    self.assertEqual(d[i], 0)
                    self.assertEqual(d[1596+i], armor)
                    self.assertEqual(struct.unpack_from("<I", d, 228+i*4)[0], hp*256)
                    for col, value in ((1140, shields), (1824, time), (2280, cost), (2736, gas)):
                        self.assertEqual(struct.unpack_from("<H", d, col+2*i)[0], value)
                    sid = struct.unpack_from("<H", d, 3192+i*2)[0]
                    offset = struct.unpack_from("<H", table, 2*sid)[0]
                    self.assertEqual(table[offset:].split(b"\0", 1)[0], label.encode())

    def test_stat_only_and_missing_names(self):
        data = scenario()+section(b"UNIS", settings(4048))
        unchanged = apply(data, [self.unit[:-1]+[""]], terrain=[], units=[])
        self.assertEqual(len(unchanged), len(data))
        with self.assertRaises(ValueError):
            apply(data, [self.unit])
        with self.assertRaises(ValueError):
            apply(scenario(), [self.unit])
        full = data + section(b"STR ", struct.pack("<HH", 1, 4)+b"Used\0")
        with self.assertRaises(ValueError):
            apply(full, [self.unit])

    def test_invalid_edits(self):
        data = map_data()
        for rows in ([], None, [self.unit]*2, [self.unit[:-1]], [self.unit[:-1]+["A"*23]],
                     [self.unit[:-1]+["bad\0"]], [self.unit[:-1]+["é"]], [[True]+self.unit[1:]],
                     [[228]+self.unit[1:]], [[20, 0]+self.unit[2:]], [[20, 2, 0, 256]+self.unit[4:]]):
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                apply(data, rows)
        for options in (dict(version=3), dict(version=4, added=[[48, 80, 7, 1]]), dict(added=[])):
            with self.assertRaises(ValueError):
                apply(data, [self.unit], **options)
