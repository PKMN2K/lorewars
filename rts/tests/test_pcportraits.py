# SPDX-License-Identifier: GPL-3.0-or-later
"""Synthetic campaign and portrait tables. No original game files needed."""
import base64
from pathlib import Path
import struct
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import pcportraits as portraits


def section(tag, unit, disabled=False):
    record = bytearray(2400)
    op = 5 if tag == b"MBRF" else 7
    struct.pack_into("<HBBB", record, 320 + 24, unit, op, 0, 2 if disabled else 0)
    return struct.pack("<4sI", tag, len(record)) + record


class PortraitTests(unittest.TestCase):
    def setUp(self):
        self.chk = section(b"MBRF", 6) + section(b"TRIG", 27)
        self.units = bytearray(19876)
        for unit in (6, 27):
            struct.pack_into("<H", self.units, 14404 + unit * 2, 3)
        idle = b"Actor\\Fid0\0"
        strings = struct.pack("<HHH", 2, 6, 6 + len(idle)) + idle + b"Actor\\Tlk0\0"
        self.clip = bytearray(122)
        struct.pack_into("<4sIIIi", self.clip, 0, b"SMK2", 60, 56, 1, -10000)
        struct.pack_into("<I", self.clip, 52, 1)
        struct.pack_into("<I", self.clip, 104, 12)
        self.files = {"arr/portdata.tbl": strings, "portrait/actor/fid00.smk": self.clip,
                      "portrait/actor/tlk02.smk": self.clip}
        self.table(90)

    def table(self, count):
        records = bytearray(count * 12)
        struct.pack_into("<I", records, 3 * 4, 1)
        struct.pack_into("<I", records, (count + 3) * 4, 2)
        for i, weight in enumerate([85, 5, 5, 5]):
            records[(8 + i) * count + 3] = weight
        self.files["arr/portdata.dat"] = records

    def collect(self):
        return portraits.collect(self.chk, self.units, self.files.__getitem__)

    def test_discs_and_shared_portrait(self):
        for count in (90, 110):
            self.table(count)
            bank = self.collect()
            self.assertEqual(bank["units"], {"6": 0, "27": 0})
            self.assertEqual(len(bank["faces"]), 1)
            face = bank["faces"][0]
            self.assertEqual(face["weights"], [85, 5, 5, 5])
            self.assertEqual(base64.b64decode(face["idle"][0]), self.clip)
            self.assertEqual(face["talk"], ["", "", face["idle"][0], ""])

    def test_only_enabled_speakers(self):
        disabled = bytearray(section(b"MBRF", 4))
        disabled[8 + 2368] = 8
        extra = disabled + section(b"TRIG", 42, True) + section(b"TRIG", 228)
        self.assertEqual(portraits.speakers(self.chk + extra), {6, 27})
        self.assertFalse(portraits.speakers(self.chk[:-1]))
        self.assertFalse(portraits.speakers(section(b"UNIT", 12)))

    def test_unsupported_or_incomplete_source(self):
        self.assertEqual(portraits.stem(b"\1\0\4\0../evil\0", 1), "")
        self.assertFalse(portraits.collect(self.chk, self.units[:-1], self.files.__getitem__))
        self.clip[4] = 15
        self.assertFalse(self.collect())
        self.clip[4] = 60
        del self.files["portrait/actor/tlk02.smk"]
        self.assertFalse(any(self.collect()["faces"][0]["talk"]))
        del self.files["arr/portdata.tbl"]
        self.assertFalse(self.collect())


if __name__ == "__main__":
    unittest.main()
