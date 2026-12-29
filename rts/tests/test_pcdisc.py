# SPDX-License-Identifier: GPL-3.0-or-later
"""Synthetic checks. No disc, native reader or copyrighted game data required."""
from pathlib import Path
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import cartridge
import graphics
import pcdisc
from mpq_reader import Item, _Found, _find_data_type


class PCTests(unittest.TestCase):
    def test_mission_sounds(self):
        import base64
        import io
        import wave

        with io.BytesIO() as f:
            with wave.open(f, "wb") as w:
                w.setparams((1, 2, 22050, 0, "NONE", ""))
                w.writeframes(bytes(440))
            sample = f.getvalue()
        mission = Item("campaign/one/staredit/scenario.chk", 2400, 1)
        clip = Item("campaign/one/staredit/wav/line.wav", len(sample), 2)
        other = Item("campaign/two/staredit/wav/line.wav", len(sample), 3)
        strings = b"\x01\0\x04\0StarEdit\\wav\\Line.wav\0"
        header = struct.pack("<4sI", b"STR ", len(strings)) + strings
        for tag, op in [(b"TRIG", 7), (b"TRIG", 8), (b"MBRF", 8), (b"MBRF", 2)]:
            record = bytearray(2400)
            record[346] = op
            record[328] = 1
            chk = header + struct.pack("<4sI", tag, len(record)) + record
            self.assertEqual(pcdisc.mission_sounds(chk, mission, [other, clip],
                             lambda e: sample if e == clip else b""), {"1": [22050, base64.b64encode(bytes(440)).decode()]})
            self.assertEqual(pcdisc.mission_sounds(chk, mission, [other], lambda e: sample), {})
            self.assertEqual(pcdisc.mission_sounds(chk, mission, [clip], lambda e: sample[:-1]), {})
            self.assertEqual(pcdisc.mission_sounds(chk[:-1], mission, [clip], lambda e: sample), {})
            disabled = bytearray(chk)
            disabled[-2400+348] = 2
            self.assertEqual(pcdisc.mission_sounds(disabled, mission, [clip], lambda e: self.fail("disabled")), {})

    def test_research_tables(self):
        import base64
        for u, t, ups, skills in [(46, 24, 920, 432), (61, 44, 1281, 836)]:
            upgrades, tech = bytearray(ups), bytearray(skills)
            struct.pack_into("<H", upgrades, 16 * u, 1)
            struct.pack_into("<H", tech, 14 * t + 2, 2)
            files = {"arr/upgrades.dat": bytes(upgrades), "arr/techdata.dat": bytes(tech),
                     "rez/stat_txt.tbl": struct.pack("<3H", 2, 6, 12) + b"Range\0Boost\0"}
            db = pcdisc.research_tables(files.__getitem__)
            self.assertEqual(len(db["names"]), u + t)
            self.assertEqual(db["names"][0], "Range")
            self.assertEqual(db["names"][u+1], "Boost")
            self.assertEqual(base64.b64decode(db["upgrades"]), upgrades)
            self.assertEqual(base64.b64decode(db["tech"]), tech)
            files["arr/techdata.dat"] = bytes(432 if t == 44 else 836)
            with self.assertRaises(ValueError):
                pcdisc.research_tables(files.__getitem__)

    def test_campaign_banks(self):
        import base64
        files = {"scripts/aiscript.bin": b"a" * 128}
        main, bw = pcdisc.ai_banks(files.__getitem__)
        self.assertEqual(base64.b64decode(main), b"a" * 128)
        self.assertEqual(bw, "")
        files["scripts/bwscript.bin"] = b"b" * 456
        self.assertEqual(base64.b64decode(pcdisc.ai_banks(files.__getitem__)[1]), b"b" * 456)
        files["scripts/aiscript.bin"] = bytes(65537)
        with self.assertRaises(ValueError):
            pcdisc.ai_banks(files.__getitem__)

    def test_find_data_for_each_bundled_stormlib(self):
        # Both are x64, but their file name buffers have different lengths.
        # A shifted block index makes otherwise distinct scenarios look identical.
        for platform, start in (("win32", 264), ("linux", 1024)):
            with self.subTest(platform=platform):
                record = _find_data_type(platform)
                self.assertEqual(record.base.offset, start)
                buf = bytearray(4096)
                buf[:9] = b"map.scx\0\0"
                struct.pack_into("<Q8I", buf, start, 0, 7, 488, 17902, 1, 8695, 0, 0, 1033)
                row = record.from_buffer_copy(buf)
                self.assertEqual(row.name, b"map.scx")
                self.assertEqual((row.block, row.size, row.locale), (488, 17902, 1033))
        self.assertEqual(_Found.block.offset, 276 if sys.platform == "win32" else 1036)

    def test_scenario_title_is_not_always_string_one(self):
        table = struct.pack("<HHH", 2, 6, 16) + b"voice.wav\0Orbit\0"
        data = struct.pack("<4sI", b"STR ", len(table)) + table
        self.assertEqual(pcdisc.scenario_title(data + struct.pack("<4sIHH", b"SPRP", 4, 2, 0), ""), "Orbit")
        self.assertEqual(pcdisc.scenario_title(data + struct.pack("<4sIHH", b"SPRP", 4, 1, 0), ""), "")
        self.assertEqual(pcdisc.scenario_title(data + struct.pack("<4sIHH", b"SPRP", 4, 9, 0), "Map"), "Map")

    def test_map_ids_are_source_bound(self):
        items = [Item("campaign/team/tutorial/staredit/scenario.chk", 123, 10),
                 Item("multimaps/addon/test.scx", 50, 20),
                 Item("files/dummy.exe", 1, 31), Item("other/stray.scm", 1, 40)]
        self.assertEqual([x for x, _ in pcdisc.candidates(items, "BW")], ["BW-C0010", "BW-M0020"])
        self.assertEqual([x for x, _ in pcdisc.candidates(items, "SC")], ["SC-C0010", "SC-M0020"])

    def test_asset_only_tilesets(self):
        for key, count in (("SC", 5), ("BW", 8)):
            for n in range(count):
                self.assertEqual(pcdisc.tileset_id(key, f"{key}-T{n}"), n)
            for invalid in (None, f"{key}-T{count}", "SC-M0001", "BW-C0001", "T1", "../bad"):
                self.assertIsNone(pcdisc.tileset_id(key, invalid))
        self.assertIsNone(pcdisc.tileset_id("SC", "BW-T0"))
        with self.assertRaisesRegex(ValueError, "both ISO images"):
            pcdisc.attach_art({"tileset": 6}, "BW", 6, None, False, "ISO images")
        self.assertTrue(pcdisc.attach_art({}, "BW", 0, None, False, "Data ZIPs")["basic"])

    def test_wrong_iso_is_rejected_before_native_load(self):
        with tempfile.TemporaryDirectory() as td:
            path = Path(td) / "empty.ISO"
            path.write_bytes(bytes(65536))
            with self.assertRaises(ValueError):
                cartridge.request("catalog", path)

    def test_pc_minitile_and_row_stride(self):
        group = bytes(20) + struct.pack("<16H", 32, *([0] * 15))
        refs = struct.pack("<16H", 0, 1, *([0] * 14))
        table, pixels = graphics.terrain(bytes(range(64)), bytes(32 * 32) + refs, group, mini=8)
        self.assertEqual(table[:2], b"\x20\x00")
        start = 32 * graphics.WIDTH
        self.assertEqual(bytes(pixels[start:start+16]), bytes(range(8)) + bytes(range(7, -1, -1)))
        self.assertEqual(len(pixels), 64 * graphics.WIDTH)
        with self.assertRaises(ValueError):
            graphics.terrain(bytes(16), refs, bytes(52), mini=8)

    def test_columns_do_not_shift(self):
        self.assertEqual(pcdisc.widen(b"abcdef", 2, 3, [1, 2]), b"ab\0cdef\0\0")
        with self.assertRaises(ValueError):
            pcdisc.widen(b"a", 2, 3, [1])
        old = bytearray(19192)
        old[5892], old[6120] = 4, 100
        old[14404] = 50
        original = bytes(old)
        data = {"arr/units.dat": original, "arr/flingy.dat": bytes(2760), "arr/weapons.dat": bytes(4200)}
        u, f, w = pcdisc.tables(data.__getitem__)
        self.assertEqual((len(u), len(f), len(w)), (19876, 3135, 5460))
        self.assertEqual((u[5892], u[6120], u[6348], u[6576], u[14860]), (4, 1, 130, 0, 50))
        self.assertEqual(data["arr/units.dat"], original)


if __name__ == "__main__":
    unittest.main()
