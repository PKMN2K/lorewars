# SPDX-License-Identifier: GPL-3.0-or-later
"""Expanded-unit exporter checks. Only the last test needs a private US image."""
import copy
import json
import os
from pathlib import Path
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend"))
import cart_runtime as rt
import cart_sprites as art
import cart_units
import cartridge
import rombuild


def sample():
    return json.loads((ROOT / "examples/Scout-Flight.lwpatch").read_text())


def compile_units(doc):
    palette = struct.pack(">256H", *(i * 257 for i in range(256)))
    return cart_units.prepare(doc, dict(width=64, height=64, units=7), palette)


class ExpandedUnits(unittest.TestCase):
    def test_ids_and_frames(self):
        doc = sample()
        ids, added, bank = compile_units(doc)
        self.assertEqual(ids, {65536: 256, 65537: 257})
        self.assertEqual(added, [[1776, 1840, 256, 1], [1936, 1840, 257, 1]])
        doc["objects"]["types"].reverse()
        self.assertEqual(compile_units(doc), (ids, added, bank))
        self.assertFalse(any(bank[rt.LIVE-rt.BASE:rt.ART-rt.BASE]))
        pointers = set()
        for i, (profile, image, label, count) in enumerate(((0, 239, b"Rover", 229), (8, 243, b"Kestrel", 17))):
            pos = rt.DEFS-rt.BASE + rt.STRIDE*i
            kind, native, obj, ptr, main, name = struct.unpack_from(">HHIIHx17s", bank, pos)
            self.assertEqual((kind, native, obj, main, name.rstrip(b"\0")),
                             (256+i, profile, 65536+i, image, label))
            self.assertGreaterEqual(ptr, rt.ART)
            self.assertNotIn(ptr, pointers)
            pointers.add(ptr)
            start = ptr-rt.BASE
            self.assertEqual(struct.unpack_from(">3H", bank, start), (count, 32, 32))
            for n in range(count):
                x, y, w, h, addr = struct.unpack_from(">4BI", bank, start+6+8*n)
                self.assertTrue(x+w <= 32 and y+h <= 32 and w*h > 0)
                self.assertTrue(ptr+6+count*8 <= addr < rt.BASE+len(bank))
                for row in range(h):
                    p = addr-rt.BASE
                    p += struct.unpack_from("<H", bank, p+2*row)[0]
                    width = 0
                    while width < w:
                        cmd = bank[p]
                        self.assertGreater(cmd & 127, 0)
                        width += cmd & 127
                        p += 1
                        if cmd < 128:
                            self.assertTrue(all(c >= 16 for c in bank[p:p+cmd]))
                            p += cmd
                    self.assertEqual(width, w)

    def test_full_id_range_with_shared_art(self):
        doc = sample()
        obj = doc["objects"]
        first = obj["sprites"]["clips"][0]
        obj["next_id"] = 65601
        obj["types"] = [dict(obj["types"][0], id=65536+n) for n in range(64)]
        obj["sprites"]["clips"] = [dict(first, object=t["id"], count=1, directions=1)
                                   for t in obj["types"]]
        obj["units"][1][0] = 65599
        ids, added, bank = compile_units(doc)
        self.assertEqual(list(ids.values()), list(range(256, 320)))
        self.assertEqual(added[-1][2], 319)
        self.assertEqual(struct.unpack_from(">HHI", bank, rt.DEFS-rt.BASE+63*32), (319, 0, 65599))
        obj["types"].append(dict(obj["types"][0], id=65600))
        with self.assertRaisesRegex(ValueError, "1–64"):
            compile_units(doc)

    def test_different_types_can_share_profile(self):
        doc = sample()
        obj = doc["objects"]
        obj["types"][1]["role"] = 0
        obj["units"].append([65537, 2, 4, 5])
        ids, added, bank = compile_units(doc)
        self.assertEqual(added[-1], [144, 176, ids[65537], 2])
        self.assertEqual(struct.unpack_from(">HH", bank, rt.DEFS-rt.BASE+32), (257, 0))
        self.assertEqual(art.slot(68, False), ("idle", 0, 1, 0))
        self.assertEqual(art.slot(85, False), ("move", 0, 8, 0))
        self.assertEqual(art.slot(228, False), ("death", 7, 8, 8))

    def test_transparency_and_offsets(self):
        c = dict(cols=1, rows=1, scale=100, x=0, y=0)
        clip = c, 2, 1, bytes([12, 13, 14, 127, 17, 18, 19, 128])
        box, body, visible = art.frame(clip, 0, lambda *rgb: 88)
        self.assertEqual(box, (8, 12, 16, 8))
        self.assertTrue(visible)
        self.assertEqual(body[16:26], bytes([136, 8]+[88]*8))
        c["x"] = -64
        with self.assertRaises(ValueError):
            art.frame(clip, 0, lambda *rgb: 88)

    def test_reject_bad_input(self):
        base = sample()
        for edit in (
            lambda o: o["types"][1].update(id=65536),
            lambda o: o["types"][1].update(id=227),
            lambda o: o["types"][0].update(role=2),
            lambda o: o["types"][0].update(name="Rover\n"),
            lambda o: o["types"][0].update(weapon=11),
            lambda o: o.update(mission={}),
            lambda o: o.update(units=[[65536, 2, 64, 0]]),
            lambda o: o.update(units=[[65538, 2, 10, 10]]),
            lambda o: o.update(units=o["units"]*350),
            lambda o: o.update(units=[]),
            lambda o: o["sprites"]["clips"].pop(0),
            lambda o: o["sprites"]["clips"][0].update(count=1024),
            lambda o: o["sprites"]["sheets"][0].update(png="YWJj"),
            lambda o: o["sprites"]["clips"].append(o["sprites"]["clips"][0]),
        ):
            doc = copy.deepcopy(base)
            edit(doc["objects"])
            with self.subTest(edit=edit.__code__.co_firstlineno), self.assertRaises(ValueError):
                compile_units(doc)
        with patch.object(rt, "LIMIT", rt.ART+1024), self.assertRaisesRegex(ValueError, "192 KiB"):
            compile_units(base)
        with self.assertRaises(ValueError):
            rt.install(bytes(16), bytearray(rt.ART-rt.BASE+16), 1)

    @unittest.skipUnless(os.environ.get("LOREWARS_TEST_ROM"), "optional private cartridge check")
    def test_private_rom(self):
        source = Path(os.environ["LOREWARS_TEST_ROM"])
        doc = sample()
        member = doc["entry"]
        with tempfile.TemporaryDirectory() as folder:
            out = Path(folder)/"scout.n64"
            _, rom = cartridge.load_source(source)
            self.assertEqual(rt.checksum(rom), rom[16:24])
            original = cartridge.rom_entry(rom, member)[0]
            for target in ("retail", "homebrew"):
                with self.assertRaisesRegex(ValueError, "Expanded retail"):
                    rombuild.build(source, member, doc, out, target)
                self.assertFalse(out.exists())
            result = rombuild.build(source, member, doc, out, "expanded")
            self.assertEqual(result["storage"]["custom_ids"], {65536: 256, 65537: 257})
            order, image = cartridge.rom_info.normalize_rom(out.read_bytes())
            self.assertEqual(order, "n64")
            self.assertEqual(len(image), 64*1024**2)
            self.assertEqual(rt.checksum(image), image[16:24])
            self.assertNotEqual(rom[16:24], image[16:24])
            edited = cartridge.rom_entry(image, member)[0]
            a, size = rombuild.sections(original)[b"UNIT"]
            b, new_size = rombuild.sections(edited)[b"UNIT"]
            self.assertEqual(new_size, size+3*36)
            self.assertEqual(edited[b:b+size], original[a:a+size])
            self.assertEqual([struct.unpack_from("<H", edited, b+size+36*i+8)[0]
                              for i in range(3)], [0, 256, 257])
            code, _ = rt.runtime(2)
            self.assertEqual(image[rt.BANK:rt.BANK+len(code)], code)
            self.assertEqual(cartridge.load_source(source)[1], rom)
